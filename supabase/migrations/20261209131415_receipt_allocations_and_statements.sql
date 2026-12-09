begin;
create table public.erp_receipts (
 id uuid primary key default gen_random_uuid(), company_id integer not null, customer_id uuid not null,
 receipt_number text not null, received_date date not null,
 amount_fils bigint not null check(amount_fils between 1 and 1000000000000),
 method text not null check(method in ('cash','bank_transfer','cheque','other')),
 reference text not null default '', notes text not null default '',
 initial_inputs jsonb not null default '[]'::jsonb,
 company_snapshot jsonb not null, customer_snapshot jsonb not null,
 created_at timestamptz not null default now(), created_by uuid not null,
 foreign key(company_id,customer_id) references public.erp_customers(company_id,id),
 unique(company_id,id),unique(company_id,receipt_number)
);
create index erp_receipts_customer_idx on public.erp_receipts(company_id,customer_id);
create unique index erp_receipts_reference_unique on public.erp_receipts(company_id,method,lower(trim(reference))) where method in ('bank_transfer','cheque') and trim(reference)<>'';
create table public.erp_receipt_batches (
 id uuid primary key default gen_random_uuid(),company_id integer not null,receipt_id uuid not null,
 inputs jsonb not null,lines jsonb not null,total_fils bigint not null check(total_fils>0),
 allocation_date date not null,created_at timestamptz not null default now(),created_by uuid not null,
 foreign key(company_id,receipt_id) references public.erp_receipts(company_id,id)
);
create index erp_receipt_batches_receipt_idx on public.erp_receipt_batches(company_id,receipt_id);
create function erp_private.receipt_guard() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501'; end if;
 perform 1 from public.erp_customers c where c.id=new.customer_id and c.company_id=new.company_id for update;
 if not found then raise exception 'Customer not found';end if;
 if new.received_date> (now() at time zone 'Asia/Dubai')::date or new.received_date<date '2000-01-01' then raise exception 'Invalid receipt date';end if;
 if new.method in ('bank_transfer','cheque') and trim(new.reference)='' then raise exception 'Payment reference required';end if;
 if jsonb_typeof(new.initial_inputs) is distinct from 'array' or jsonb_array_length(new.initial_inputs)>200 then raise exception 'Invalid allocation list';end if;
 new.receipt_number:=erp_private.allocate_document_number(new.company_id,'receipt',extract(year from now() at time zone 'Asia/Dubai')::int);
 select to_jsonb(c) into new.company_snapshot from public.erp_company c where c.id=new.company_id;
 select to_jsonb(c) into new.customer_snapshot from public.erp_customers c where c.id=new.customer_id and c.company_id=new.company_id;
 new.created_by:=auth.uid();return new;
end;
$$;
create function erp_private.receipt_batch_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare r public.erp_receipts%rowtype; i public.erp_invoices%rowtype; item jsonb; iid uuid; amount bigint; prior bigint; sum_amount bigint:=0; receipt_prior bigint; seen uuid[]:='{}'; result jsonb:='[]'; p_customer uuid; effective_date date;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 select * into r from public.erp_receipts x where x.id=new.receipt_id and x.company_id=new.company_id;
 if not found then raise exception 'Receipt not found';end if;
 perform 1 from public.erp_customers c where c.id=r.customer_id and c.company_id=r.company_id for update;
 if jsonb_typeof(new.inputs) is distinct from 'array' or jsonb_array_length(new.inputs) not between 1 and 200 then raise exception 'Enter 1 to 200 allocations';end if;
 select coalesce(sum(b.total_fils),0) into receipt_prior from public.erp_receipt_batches b where b.company_id=r.company_id and b.receipt_id=r.id;
 new.allocation_date:=case when new.id=r.id then r.received_date else (now() at time zone 'Asia/Dubai')::date end;
 if new.id=r.id and new.inputs is distinct from r.initial_inputs then raise exception 'Initial allocation mismatch';end if;
 for item in select value from jsonb_array_elements(new.inputs) loop
  iid:=(item->>'invoice_id')::uuid;amount:=(item->>'amount_fils')::bigint;
  if iid is null or amount is null or amount<=0 or amount>1000000000000 or iid=any(seen) then raise exception 'Invalid or duplicate allocation';end if;
  seen:=array_append(seen,iid);
  select * into i from public.erp_invoices x where x.id=iid and x.company_id=r.company_id and x.status='issued';
  if not found then raise exception 'Issued invoice required';end if;
  select p.customer_id into p_customer from public.erp_projects p where p.id=i.project_id and p.company_id=i.company_id;
  if p_customer is distinct from r.customer_id then raise exception 'Invoice belongs to another customer';end if;
  select coalesce(sum((l.value->>'amount_fils')::bigint),0) into prior from public.erp_receipt_batches b cross join lateral jsonb_array_elements(b.lines) l where b.company_id=r.company_id and l.value->>'invoice_id'=iid::text;
  if prior+amount>i.total_fils then raise exception 'Allocation exceeds outstanding invoice balance';end if;
  sum_amount:=sum_amount+amount;
  effective_date:=greatest(new.allocation_date,(i.issued_at at time zone 'Asia/Dubai')::date);
  result:=result||jsonb_build_array(jsonb_build_object('invoice_id',iid,'invoice_number',i.invoice_number,'project_id',i.project_id,'amount_fils',amount,'effective_date',effective_date));
 end loop;
 if receipt_prior+sum_amount>r.amount_fils then raise exception 'Allocation exceeds available receipt credit';end if;
 new.lines:=result;new.total_fils:=sum_amount;new.created_by:=auth.uid();return new;
end;
$$;
create function erp_private.receipt_initial_batch() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if jsonb_array_length(new.initial_inputs)>0 then
  insert into public.erp_receipt_batches(id,company_id,receipt_id,inputs) values(new.id,new.company_id,new.id,new.initial_inputs);
 end if;return new;
end;
$$;
revoke all on function erp_private.receipt_guard(),erp_private.receipt_batch_guard(),erp_private.receipt_initial_batch() from public,anon,authenticated;
create trigger erp_receipt_guard before insert on public.erp_receipts for each row execute function erp_private.receipt_guard();
create trigger erp_receipt_batch_guard before insert on public.erp_receipt_batches for each row execute function erp_private.receipt_batch_guard();
create trigger erp_receipt_initial after insert on public.erp_receipts for each row execute function erp_private.receipt_initial_batch();
alter table public.erp_receipts enable row level security;
alter table public.erp_receipt_batches enable row level security;
revoke all on public.erp_receipts,public.erp_receipt_batches from public,anon,authenticated;
grant select on public.erp_receipts,public.erp_receipt_batches to authenticated;
grant insert(id,company_id,customer_id,received_date,amount_fils,method,reference,notes,initial_inputs) on public.erp_receipts to authenticated;
grant insert(id,company_id,receipt_id,inputs) on public.erp_receipt_batches to authenticated;
grant select,insert on public.erp_receipts,public.erp_receipt_batches to service_role;
create policy receipt_read on public.erp_receipts for select to authenticated using(exists(select 1 from public.erp_company_access a where a.company_id=erp_receipts.company_id and a.user_id=(select auth.uid())));
create policy receipt_create on public.erp_receipts for insert to authenticated with check(exists(select 1 from public.erp_company_access a where a.company_id=erp_receipts.company_id and a.user_id=(select auth.uid())));
create policy batch_read on public.erp_receipt_batches for select to authenticated using(exists(select 1 from public.erp_company_access a where a.company_id=erp_receipt_batches.company_id and a.user_id=(select auth.uid())));
create policy batch_create on public.erp_receipt_batches for insert to authenticated with check(exists(select 1 from public.erp_company_access a where a.company_id=erp_receipt_batches.company_id and a.user_id=(select auth.uid())));
create view public.erp_allocations with(security_invoker=true) as
 select b.company_id,b.receipt_id,b.id as batch_id,(l.value->>'invoice_id')::uuid as invoice_id,l.value->>'invoice_number' as invoice_number,(l.value->>'project_id')::uuid as project_id,(l.value->>'amount_fils')::bigint as amount_fils,(l.value->>'effective_date')::date as effective_date
 from public.erp_receipt_batches b cross join lateral jsonb_array_elements(b.lines) l;
create view public.erp_invoice_balances with(security_invoker=true) as
 select i.id,i.company_id,i.project_id,p.customer_id,i.invoice_number,i.kind,i.subject,i.issued_at,i.total_fils,
 coalesce(a.paid,0)::bigint as paid_fils,(i.total_fils-coalesce(a.paid,0))::bigint as outstanding_fils
 from public.erp_invoices i join public.erp_projects p on p.id=i.project_id and p.company_id=i.company_id
 left join lateral(select sum(a.amount_fils) paid from public.erp_allocations a where a.company_id=i.company_id and a.invoice_id=i.id) a on true where i.status='issued';
create view public.erp_receipt_balances with(security_invoker=true) as
 select r.*,coalesce(b.allocated,0)::bigint as allocated_fils,(r.amount_fils-coalesce(b.allocated,0))::bigint as credit_fils
 from public.erp_receipts r left join lateral(select sum(b.total_fils) allocated from public.erp_receipt_batches b where b.company_id=r.company_id and b.receipt_id=r.id) b on true;
revoke all on public.erp_allocations,public.erp_invoice_balances,public.erp_receipt_balances from public,anon,authenticated;
grant select on public.erp_allocations,public.erp_invoice_balances,public.erp_receipt_balances to authenticated,service_role;
create function public.erp_statement(p_company integer,p_customer uuid,p_project uuid,p_start date,p_end date) returns jsonb language sql stable security invoker set search_path='' as $$
with authorized as (
 select c.id from public.erp_customers c where c.company_id=p_company and c.id=p_customer and p_start<=p_end
 and (p_project is null or exists(select 1 from public.erp_projects p where p.company_id=p_company and p.customer_id=p_customer and p.id=p_project))
), ledger as (
 select (i.issued_at at time zone 'Asia/Dubai')::date as entry_date,i.invoice_number as reference,i.subject as description,i.total_fils as debit_fils,0::bigint as credit_fils,i.id::text as sort_id
 from public.erp_invoice_balances i join authorized c on c.id=i.customer_id where i.company_id=p_company and (p_project is null or i.project_id=p_project)
 union all
 select r.received_date,r.receipt_number,'Payment received',0,r.amount_fils,r.id::text from public.erp_receipts r join authorized c on c.id=r.customer_id where r.company_id=p_company and p_project is null
 union all
 select a.effective_date,r.receipt_number,'Allocated payment - '||a.invoice_number,0,a.amount_fils,a.batch_id::text||a.invoice_id::text from public.erp_allocations a join public.erp_receipts r on r.id=a.receipt_id and r.company_id=a.company_id join authorized c on c.id=r.customer_id where a.company_id=p_company and p_project is not null and a.project_id=p_project
), opening as (select coalesce(sum(debit_fils-credit_fils),0)::bigint as amount from ledger where entry_date<p_start),
 period as (select * from ledger where entry_date between p_start and p_end),
 totals as (select coalesce(sum(debit_fils),0)::bigint as debit,coalesce(sum(credit_fils),0)::bigint as credit from period)
select case when not exists(select 1 from authorized) then null else jsonb_build_object('opening_fils',opening.amount,'debit_fils',totals.debit,'credit_fils',totals.credit,'closing_fils',opening.amount+totals.debit-totals.credit,'entries',coalesce((select jsonb_agg(to_jsonb(period) order by entry_date,reference,sort_id) from period),'[]'::jsonb)) end from opening,totals;
$$;
revoke all on function public.erp_statement(integer,uuid,uuid,date,date) from public,anon,authenticated;
grant execute on function public.erp_statement(integer,uuid,uuid,date,date) to authenticated;
commit;
