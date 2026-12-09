begin;
create table public.erp_expenses (
 id uuid primary key default gen_random_uuid(), company_id integer not null references public.erp_company(id),
 kind text not null check(kind in ('admin','material')), expense_date date not null,
 description text not null default '', location text not null default '',
 supplier text not null default '', invoice_reference text not null default '', remarks text not null default '',
 supplier_trn text not null default '' check(supplier_trn='' or supplier_trn ~ '^[0-9]{15}$'),
 net_fils bigint not null check(net_fils between 1 and 1000000000000),
 vat_fils bigint not null default 0 check(vat_fils between 0 and 1000000000000),
 gross_fils bigint generated always as (net_fils+vat_fils) stored,
 recoverable_vat_fils bigint not null default 0 check(recoverable_vat_fils between 0 and vat_fils),
 allocation_inputs jsonb not null default '[]', allocations jsonb not null default '[]',
 unallocated_net_fils bigint not null default 0, unallocated_vat_fils bigint not null default 0,
 unallocated_recoverable_fils bigint not null default 0,
 version integer not null default 1, correction_reason text not null default '',
 created_at timestamptz not null default now(),updated_at timestamptz not null default now(),created_by uuid not null,
 unique(company_id,id),check(vat_fils<=net_fils),
 check(kind<>'admin' or (length(trim(description))>0 and allocation_inputs='[]'::jsonb)),
 check(kind<>'material' or (length(trim(supplier))>0 and length(trim(invoice_reference))>0)),
 check(recoverable_vat_fils=0 or (supplier_trn<>'' and trim(invoice_reference)<>''))
);
create unique index erp_expense_supplier_reference on public.erp_expenses(company_id,lower(trim(supplier)),lower(trim(invoice_reference))) where kind='material';
create index erp_expenses_date_idx on public.erp_expenses(company_id,expense_date,kind);
create table public.erp_expense_history (
 id bigint generated always as identity primary key,company_id integer not null,expense_id uuid not null,
 old_version integer not null,old_record jsonb not null,new_record jsonb not null,reason text not null,
 changed_by uuid not null,changed_at timestamptz not null default now(),
 foreign key(company_id,expense_id) references public.erp_expenses(company_id,id),unique(expense_id,old_version)
);
create index erp_expense_history_company_idx on public.erp_expense_history(company_id,expense_id);
create function erp_private.expense_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare item jsonb; pid uuid; pname text; pnumber text; amount bigint; seen uuid[]:='{}'; result jsonb:='[]';
 cumulative bigint:=0; allocated_vat bigint:=0; allocated_rec bigint:=0; part_vat bigint; part_rec bigint;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 if tg_op='UPDATE' then
  if (new.id,new.company_id,new.kind) is distinct from (old.id,old.company_id,old.kind) then raise exception 'Immutable expense identity';end if;
  if length(trim(new.correction_reason))<3 then raise exception 'Correction reason required';end if;
  new.version:=old.version+1;
 else new.created_by:=auth.uid();new.correction_reason:='';end if;
 if new.expense_date<date '2000-01-01' or new.expense_date>(now() at time zone 'Asia/Dubai')::date then raise exception 'Invalid expense date';end if;
 if new.net_fils is null or new.net_fils<=0 or new.net_fils>1000000000000 or new.vat_fils<0 or new.vat_fils>new.net_fils or new.recoverable_vat_fils<0 or new.recoverable_vat_fils>new.vat_fils then raise exception 'Invalid expense amounts';end if;
 if jsonb_typeof(new.allocation_inputs) is distinct from 'array' or jsonb_array_length(new.allocation_inputs)>200 then raise exception 'Invalid project allocations';end if;
 if new.kind='admin' and jsonb_array_length(new.allocation_inputs)>0 then raise exception 'Administrative expenses cannot be assigned to projects';end if;
 for item in select value from jsonb_array_elements(new.allocation_inputs) loop
  pid:=(item->>'project_id')::uuid;amount:=(item->>'net_fils')::bigint;
  if pid is null or amount is null or amount<=0 or pid=any(seen) then raise exception 'Invalid or duplicate project allocation';end if;
  seen:=array_append(seen,pid);
  select p.name,p.project_number into pname,pnumber from public.erp_projects p where p.id=pid and p.company_id=new.company_id;
  if not found then raise exception 'Project not in selected company';end if;
  cumulative:=cumulative+amount;
  if cumulative>new.net_fils then raise exception 'Allocation exceeds invoice net amount';end if;
  part_vat:=round(new.vat_fils::numeric*cumulative/new.net_fils)::bigint-allocated_vat;
  part_rec:=round(new.recoverable_vat_fils::numeric*(allocated_vat+part_vat)/greatest(new.vat_fils,1))::bigint-allocated_rec;
  allocated_vat:=allocated_vat+part_vat;allocated_rec:=allocated_rec+part_rec;
  result:=result||jsonb_build_array(jsonb_build_object('project_id',pid,'project_name',pname,'project_number',pnumber,'net_fils',amount,'vat_fils',part_vat,'recoverable_vat_fils',part_rec,'gross_fils',amount+part_vat,'cost_fils',amount+part_vat-part_rec));
 end loop;
 new.allocations:=result;
 new.unallocated_net_fils:=case when new.kind='material' then new.net_fils-cumulative else 0 end;
 new.unallocated_vat_fils:=case when new.kind='material' then new.vat_fils-allocated_vat else 0 end;
 new.unallocated_recoverable_fils:=case when new.kind='material' then new.recoverable_vat_fils-allocated_rec else 0 end;
 new.updated_at:=now();return new;
end;
$$;
create function erp_private.expense_audit() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into public.erp_expense_history(company_id,expense_id,old_version,old_record,new_record,reason,changed_by)
 values(new.company_id,new.id,old.version,to_jsonb(old),to_jsonb(new),new.correction_reason,auth.uid());return new;
end;
$$;
revoke all on function erp_private.expense_guard(),erp_private.expense_audit() from public,anon,authenticated;
create trigger erp_expenses_guard before insert or update on public.erp_expenses for each row execute function erp_private.expense_guard();
create trigger erp_expenses_audit after update on public.erp_expenses for each row execute function erp_private.expense_audit();
alter table public.erp_expenses enable row level security;
alter table public.erp_expense_history enable row level security;
revoke all on public.erp_expenses,public.erp_expense_history from public,anon,authenticated;
grant select on public.erp_expenses,public.erp_expense_history to authenticated;
grant insert(id,company_id,kind,expense_date,description,location,supplier,invoice_reference,remarks,supplier_trn,net_fils,vat_fils,recoverable_vat_fils,allocation_inputs),update(expense_date,description,location,supplier,invoice_reference,remarks,supplier_trn,net_fils,vat_fils,recoverable_vat_fils,allocation_inputs,correction_reason) on public.erp_expenses to authenticated;
grant select,insert,update on public.erp_expenses to service_role;
grant select on public.erp_expense_history to service_role;
create policy expense_read on public.erp_expenses for select to authenticated using(exists(select 1 from public.erp_company_access a where a.company_id=erp_expenses.company_id and a.user_id=(select auth.uid())));
create policy expense_create on public.erp_expenses for insert to authenticated with check(exists(select 1 from public.erp_company_access a where a.company_id=erp_expenses.company_id and a.user_id=(select auth.uid())));
create policy expense_update on public.erp_expenses for update to authenticated using(exists(select 1 from public.erp_company_access a where a.company_id=erp_expenses.company_id and a.user_id=(select auth.uid()))) with check(exists(select 1 from public.erp_company_access a where a.company_id=erp_expenses.company_id and a.user_id=(select auth.uid())));
create policy expense_history_read on public.erp_expense_history for select to authenticated using(exists(select 1 from public.erp_company_access a where a.company_id=erp_expense_history.company_id and a.user_id=(select auth.uid())));
create view public.erp_project_material_costs with(security_invoker=true) as
 select e.company_id,e.id as expense_id,e.expense_date,e.supplier,e.invoice_reference,e.remarks,
 (l.value->>'project_id')::uuid as project_id,l.value->>'project_name' as project_name,l.value->>'project_number' as project_number,
 (l.value->>'net_fils')::bigint as net_fils,(l.value->>'vat_fils')::bigint as vat_fils,(l.value->>'gross_fils')::bigint as gross_fils,
 (l.value->>'recoverable_vat_fils')::bigint as recoverable_vat_fils,(l.value->>'cost_fils')::bigint as cost_fils
 from public.erp_expenses e cross join lateral jsonb_array_elements(e.allocations) l where e.kind='material';
revoke all on public.erp_project_material_costs from public,anon,authenticated;
grant select on public.erp_project_material_costs to authenticated,service_role;
commit;
