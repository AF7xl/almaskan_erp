begin;
create table public.erp_invoices (
 id uuid primary key default gen_random_uuid(), company_id integer not null, project_id uuid not null,
 quote_id uuid not null, family_id uuid not null, kind text not null check(kind in ('invoice','tax_invoice')),
 status text not null default 'draft' check(status in ('draft','issued')),
 invoice_number text, billing_mode text not null check(billing_mode in ('full','installment','items')),
 installment_percent numeric(5,2) not null default 0 check(installment_percent between 0 and 100),
 subject text not null check(length(trim(subject)) between 1 and 250), notes text not null default '',
 inputs jsonb not null default '[]'::jsonb, lines jsonb not null default '[]'::jsonb,
 prior_net_fils bigint not null default 0, net_fils bigint not null default 0, vat_fils bigint not null default 0,total_fils bigint not null default 0,
 company_snapshot jsonb, customer_snapshot jsonb, project_snapshot jsonb, quote_number text, issued_at timestamptz,
 supply_date date, created_at timestamptz not null default now(),updated_at timestamptz not null default now(),version integer not null default 1,
 foreign key(company_id,project_id) references public.erp_projects(company_id,id),
 foreign key(company_id,quote_id) references public.erp_quotes(company_id,id),
 unique(company_id,id), unique(company_id,invoice_number),check(net_fils>=0 and vat_fils>=0 and total_fils=net_fils+vat_fils)
);
create index erp_invoices_project_idx on public.erp_invoices(company_id,project_id);
create index erp_invoices_family_idx on public.erp_invoices(company_id,family_id,status);
create function erp_private.invoice_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare
 q public.erp_quotes%rowtype; line jsonb; input jsonb; results jsonb:='[]'::jsonb; line_no integer;
 base bigint; prior bigint; charge bigint; current_net bigint:=0; prior_net bigint; prior_vat bigint; current_vat bigint;
 prev_work numeric; work numeric; mode text; manual_amount bigint; input_count integer; matched integer;
 cumulative bigint:=0; installment_allocated bigint:=0; target bigint;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501'; end if;
 perform 1 from public.erp_projects p where p.company_id=new.company_id and p.id=new.project_id for update;
 if not found then raise exception 'Project not found'; end if;
 if tg_op='INSERT' then
  if new.status<>'draft' then raise exception 'Create draft first'; end if;
 else
  if old.status<>'draft' then raise exception 'Issued invoices are immutable'; end if;
  if (new.id,new.company_id,new.project_id,new.quote_id,new.family_id,new.kind) is distinct from (old.id,old.company_id,old.project_id,old.quote_id,old.family_id,old.kind) then raise exception 'Immutable invoice identity'; end if;
  new.version:=old.version+1;
 end if;
 select * into q from public.erp_quotes x where x.id=new.quote_id and x.company_id=new.company_id and x.project_id=new.project_id and x.status='approved';
 if not found then raise exception 'Approved quotation required'; end if;
 if exists(select 1 from public.erp_quotes x where x.company_id=q.company_id and x.family_id=q.family_id and x.status='approved' and x.revision>q.revision) then raise exception 'Use latest approved revision'; end if;
 new.family_id:=q.family_id;new.quote_number:=q.quote_number;
 if exists(select 1 from public.erp_invoices i where i.company_id=q.company_id and i.family_id=q.family_id and i.status='issued' and i.quote_id<>q.id) then raise exception 'Revision after billing requires controlled contract amendment'; end if;
 if new.billing_mode='installment' and new.installment_percent<=0 then raise exception 'Enter installment percentage'; end if;
 if new.billing_mode<>'installment' and new.installment_percent<>0 then raise exception 'Unexpected installment percentage'; end if;
 if jsonb_typeof(new.inputs) is distinct from 'array' then raise exception 'Invalid billing inputs'; end if;
 input_count:=jsonb_array_length(new.inputs);
 if new.billing_mode='items' and input_count<>jsonb_array_length(q.lines) then raise exception 'One billing input per quotation item required'; end if;
 if new.billing_mode<>'items' and input_count<>0 then raise exception 'Unexpected item inputs'; end if;
 select coalesce(sum(i.net_fils),0),coalesce(sum(i.vat_fils),0) into prior_net,prior_vat from public.erp_invoices i where i.company_id=q.company_id and i.family_id=q.family_id and i.status='issued';
 for line in select value from jsonb_array_elements(q.lines) loop
  line_no:=(line->>'line_no')::integer;base:=(line->>'net_fils')::bigint;
  select coalesce(sum((l.value->>'charge_fils')::bigint),0) into prior
  from public.erp_invoices i cross join lateral jsonb_array_elements(i.lines) l
  where i.company_id=q.company_id and i.family_id=q.family_id and i.status='issued' and (l.value->>'line_no')::integer=line_no;
  select (l.value->>'work_percent')::numeric into prev_work
  from public.erp_invoices i cross join lateral jsonb_array_elements(i.lines) l
  where i.company_id=q.company_id and i.family_id=q.family_id and i.status='issued' and (l.value->>'line_no')::integer=line_no and l.value->>'work_percent' is not null
  order by i.issued_at desc,i.id desc limit 1;
  work:=null;manual_amount:=null;mode:=new.billing_mode;
  if new.billing_mode='full' then charge:=base-prior;
  elsif new.billing_mode='installment' then
   cumulative:=cumulative+base;
   target:=round(cumulative::numeric*new.installment_percent/100)::bigint;
   charge:=target-installment_allocated;installment_allocated:=target;
  else
   select count(*) into matched from jsonb_array_elements(new.inputs) z where (z.value->>'line_no')::integer=line_no;
   if matched<>1 then raise exception 'Duplicate or missing item input'; end if;
   select z.value into input from jsonb_array_elements(new.inputs) z where (z.value->>'line_no')::integer=line_no;
   mode:=input->>'mode';work:=(input->>'work_percent')::numeric;
   if mode is null or mode not in ('apply','display') or work is null or work<0 or work>100 or work<>round(work,2) then raise exception 'Invalid work percentage or mode'; end if;
   if mode='apply' then charge:=greatest(0,round(base::numeric*work/100)::bigint-prior);
   else
    manual_amount:=(input->>'charge_fils')::bigint;
    if manual_amount is null then raise exception 'Enter explicit billing amount for informational percentage'; end if;
    charge:=manual_amount;
   end if;
  end if;
  if charge<0 or prior<0 or prior+charge>base then raise exception 'Billing exceeds remaining quotation item amount'; end if;
  current_net:=current_net+charge;
  results:=results||jsonb_build_array(line||jsonb_build_object('contract_fils',base,'previous_billed_fils',prior,'previous_work_percent',prev_work,'work_percent',work,'billing_mode',mode,'charge_fils',charge,'remaining_fils',base-prior-charge));
 end loop;
 if current_net+prior_net>q.net_fils or current_net<=0 then raise exception 'Invoice must have positive value within remaining contract'; end if;
 current_vat:=round((prior_net+current_net)::numeric*0.05)::bigint-prior_vat;
 if current_vat<0 or current_vat+prior_vat>q.vat_fils then raise exception 'VAT reconciliation failed'; end if;
 if tg_op='UPDATE' and new.status='issued' then
  if (new.billing_mode,new.installment_percent,new.inputs,new.subject,new.notes,new.supply_date) is distinct from (old.billing_mode,old.installment_percent,old.inputs,old.subject,old.notes,old.supply_date) then raise exception 'Save edits before issuing'; end if;
  if old.lines is distinct from results or old.net_fils<>current_net or old.vat_fils<>current_vat then raise exception 'Billing changed; refresh and save draft again before issue'; end if;
  select to_jsonb(c) into new.company_snapshot from public.erp_company c where c.id=new.company_id;
  select to_jsonb(p),to_jsonb(c) into new.project_snapshot,new.customer_snapshot from public.erp_projects p join public.erp_customers c on c.id=p.customer_id and c.company_id=p.company_id where p.id=new.project_id and p.company_id=new.company_id;
  if new.kind='tax_invoice' and (coalesce(new.company_snapshot->>'trn','')='' or new.supply_date is null) then raise exception 'Tax invoice requires company TRN and supply date'; end if;
  new.invoice_number:=erp_private.allocate_document_number(new.company_id,'invoice',extract(year from now() at time zone 'Asia/Dubai')::integer);
  new.issued_at:=now();
 end if;
 new.prior_net_fils:=prior_net;new.net_fils:=current_net;new.vat_fils:=current_vat;new.total_fils:=current_net+current_vat;new.lines:=results;new.updated_at:=now();
 return new;
end;
$$;
revoke all on function erp_private.invoice_guard() from public,anon,authenticated;
create trigger erp_invoices_guard before insert or update on public.erp_invoices for each row execute function erp_private.invoice_guard();
create function erp_private.quote_billing_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare fid uuid;
begin
 if new.previous_id is null then return new; end if;
 if not exists(select 1 from public.erp_company_access a where a.company_id=new.company_id and a.user_id=(select auth.uid())) then raise exception 'Company access denied' using errcode='42501'; end if;
 perform 1 from public.erp_projects p where p.id=new.project_id and p.company_id=new.company_id for update;
 select family_id into fid from public.erp_quotes where id=new.previous_id and company_id=new.company_id;
 if exists(select 1 from public.erp_invoices i where i.company_id=new.company_id and i.family_id=fid and i.status='issued') then raise exception 'Billed quotation revision requires controlled amendment; use separate variation for additional work'; end if;
 return new;
end;
$$;
revoke all on function erp_private.quote_billing_guard() from public,anon,authenticated;
create trigger erp_quotes_billing_guard before insert or update on public.erp_quotes for each row execute function erp_private.quote_billing_guard();
alter table public.erp_invoices enable row level security;
revoke all on public.erp_invoices from public,anon,authenticated;
grant select,insert(id,company_id,project_id,quote_id,kind,billing_mode,installment_percent,subject,notes,inputs,supply_date),update(billing_mode,installment_percent,subject,notes,inputs,supply_date,status) on public.erp_invoices to authenticated;
grant select,insert,update,delete on public.erp_invoices to service_role;
create policy invoice_read on public.erp_invoices for select to authenticated using (exists(select 1 from public.erp_company_access a where a.company_id=erp_invoices.company_id and a.user_id=(select auth.uid())));
create policy invoice_create on public.erp_invoices for insert to authenticated with check (exists(select 1 from public.erp_company_access a where a.company_id=erp_invoices.company_id and a.user_id=(select auth.uid())));
create policy invoice_update on public.erp_invoices for update to authenticated using (exists(select 1 from public.erp_company_access a where a.company_id=erp_invoices.company_id and a.user_id=(select auth.uid()))) with check (exists(select 1 from public.erp_company_access a where a.company_id=erp_invoices.company_id and a.user_id=(select auth.uid())));
commit;
