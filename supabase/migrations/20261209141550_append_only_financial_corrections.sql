begin;
create table public.erp_receipt_corrections(
 id uuid primary key default gen_random_uuid(), company_id integer not null, receipt_id uuid not null,
 kind text not null check(kind in ('unallocate','void')), reason text not null check(length(trim(reason)) between 5 and 1500),
 correction_number text not null, correction_date date not null, inputs jsonb not null default '[]',lines jsonb not null,
 delta_fils bigint not null check(delta_fils<=0),created_at timestamptz not null default now(),created_by uuid not null,
 foreign key(company_id,receipt_id) references public.erp_receipts(company_id,id),
 unique(company_id,id),unique(company_id,correction_number),check(id<>receipt_id)
);
create index erp_receipt_corrections_receipt_idx on public.erp_receipt_corrections(company_id,receipt_id);
create unique index erp_receipt_void_once on public.erp_receipt_corrections(company_id,receipt_id) where kind='void';
create table public.erp_invoice_credits(
 id uuid primary key default gen_random_uuid(), company_id integer not null, invoice_id uuid not null, project_id uuid not null,
 credit_number text not null, credit_date date not null, reason text not null check(length(trim(reason)) between 5 and 1500),
 net_fils bigint not null check(net_fils>0),vat_fils bigint not null check(vat_fils>=0),total_fils bigint not null check(total_fils=net_fils+vat_fils),
 invoice_snapshot jsonb not null,created_at timestamptz not null default now(),created_by uuid not null,
 foreign key(company_id,invoice_id) references public.erp_invoices(company_id,id),
 foreign key(company_id,project_id) references public.erp_projects(company_id,id),
 unique(company_id,id),unique(company_id,credit_number),unique(company_id,invoice_id)
);
alter table public.erp_receipt_corrections enable row level security;
alter table public.erp_invoice_credits enable row level security;
revoke all on public.erp_receipt_corrections,public.erp_invoice_credits from public,anon,authenticated;
grant select on public.erp_receipt_corrections,public.erp_invoice_credits to authenticated,service_role;
grant insert(id,company_id,receipt_id,kind,reason,inputs) on public.erp_receipt_corrections to authenticated;
grant insert(id,company_id,invoice_id,reason) on public.erp_invoice_credits to authenticated;
create policy correction_read on public.erp_receipt_corrections for select to authenticated using(exists(select 1 from public.erp_company_access a where a.company_id=erp_receipt_corrections.company_id and a.user_id=(select auth.uid())));
create policy correction_create on public.erp_receipt_corrections for insert to authenticated with check(exists(select 1 from public.erp_company_access a where a.company_id=erp_receipt_corrections.company_id and a.user_id=(select auth.uid())));
create policy credit_read on public.erp_invoice_credits for select to authenticated using(exists(select 1 from public.erp_company_access a where a.company_id=erp_invoice_credits.company_id and a.user_id=(select auth.uid())));
create policy credit_create on public.erp_invoice_credits for insert to authenticated with check(exists(select 1 from public.erp_company_access a where a.company_id=erp_invoice_credits.company_id and a.user_id=(select auth.uid())));
create or replace view public.erp_allocations with(security_invoker=true) as
 select b.company_id,b.receipt_id,b.id as batch_id,(l.value->>'invoice_id')::uuid as invoice_id,l.value->>'invoice_number' as invoice_number,(l.value->>'project_id')::uuid as project_id,(l.value->>'amount_fils')::bigint as amount_fils,(l.value->>'effective_date')::date as effective_date,'allocation'::text as event_kind
 from public.erp_receipt_batches b cross join lateral jsonb_array_elements(b.lines) l
 union all
 select c.company_id,c.receipt_id,c.id,(l.value->>'invoice_id')::uuid,l.value->>'invoice_number',(l.value->>'project_id')::uuid,(l.value->>'amount_fils')::bigint,c.correction_date,c.kind
 from public.erp_receipt_corrections c cross join lateral jsonb_array_elements(c.lines) l;
create or replace view public.erp_invoice_balances with(security_invoker=true) as
 select i.id,i.company_id,i.project_id,p.customer_id,i.invoice_number,i.kind,i.subject,i.issued_at,i.total_fils,
 coalesce(a.paid,0)::bigint as paid_fils,(i.total_fils-coalesce(c.total_fils,0)-coalesce(a.paid,0))::bigint as outstanding_fils,
 coalesce(c.total_fils,0)::bigint as credited_fils,(i.total_fils-coalesce(c.total_fils,0))::bigint as effective_total_fils,c.credit_number
 from public.erp_invoices i join public.erp_projects p on p.id=i.project_id and p.company_id=i.company_id
 left join public.erp_invoice_credits c on c.company_id=i.company_id and c.invoice_id=i.id
 left join lateral(select sum(a.amount_fils) paid from public.erp_allocations a where a.company_id=i.company_id and a.invoice_id=i.id) a on true where i.status='issued';
create or replace view public.erp_receipt_balances with(security_invoker=true) as
 select r.*,coalesce(b.allocated,0)::bigint as allocated_fils,(r.amount_fils+coalesce(c.delta,0)-coalesce(b.allocated,0))::bigint as credit_fils,
 (r.amount_fils+coalesce(c.delta,0))::bigint as effective_amount_fils,coalesce(c.delta,0)<>0 as is_void
 from public.erp_receipts r
 left join lateral(select sum(a.amount_fils) allocated from public.erp_allocations a where a.company_id=r.company_id and a.receipt_id=r.id) b on true
 left join lateral(select sum(x.delta_fils) delta from public.erp_receipt_corrections x where x.company_id=r.company_id and x.receipt_id=r.id) c on true;
create view public.erp_invoice_movements with(security_invoker=true) as
 select i.company_id,i.project_id,i.id as invoice_id,i.id as event_id,i.kind,i.invoice_number as reference,i.subject as description,i.net_fils,i.vat_fils,i.total_fils,(i.issued_at at time zone 'Asia/Dubai')::date as day
 from public.erp_invoices i where i.status='issued'
 union all
 select c.company_id,c.project_id,c.invoice_id,c.id,i.kind,c.credit_number,'Full credit - '||i.invoice_number,-c.net_fils,-c.vat_fils,-c.total_fils,c.credit_date
 from public.erp_invoice_credits c join public.erp_invoices i on i.id=c.invoice_id and i.company_id=c.company_id;
create view public.erp_receipt_movements with(security_invoker=true) as
 select r.company_id,r.customer_id,r.id as receipt_id,r.id as event_id,r.receipt_number as reference,'Payment received'::text as description,r.amount_fils,r.received_date as day from public.erp_receipts r
 union all select c.company_id,r.customer_id,c.receipt_id,c.id,c.correction_number,'Receipt reversal - '||r.receipt_number,c.delta_fils,c.correction_date from public.erp_receipt_corrections c join public.erp_receipts r on r.id=c.receipt_id and r.company_id=c.company_id where c.kind='void';
revoke all on public.erp_invoice_movements,public.erp_receipt_movements from public,anon,authenticated;
grant select on public.erp_invoice_movements,public.erp_receipt_movements to authenticated,service_role;
create function erp_private.receipt_correction_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare r public.erp_receipts%rowtype; a record; item jsonb; iid uuid; amount bigint; prior bigint; seen uuid[]:='{}'; result jsonb:='[]'; n integer;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 select * into r from public.erp_receipts x where x.id=new.receipt_id and x.company_id=new.company_id;
 if not found then raise exception 'Receipt not found';end if;
 perform 1 from public.erp_customers c where c.id=r.customer_id and c.company_id=r.company_id for update;
 if exists(select 1 from public.erp_receipt_corrections c where c.company_id=r.company_id and c.receipt_id=r.id and c.kind='void') then raise exception 'Receipt already reversed';end if;
 if exists(select 1 from public.erp_receipt_batches b where b.id=new.id) then raise exception 'Correction ID conflicts with allocation';end if;
 new.correction_date:=(now() at time zone 'Asia/Dubai')::date;
 new.created_by:=auth.uid();
 select count(*)::int+1 into n from public.erp_receipt_corrections c where c.company_id=r.company_id and c.receipt_id=r.id;
 new.correction_number:=r.receipt_number||'-C'||n;
 new.delta_fils:=0;
 if jsonb_typeof(new.inputs) is distinct from 'array' then raise exception 'Invalid correction inputs';end if;
 if new.kind='void' then
  if new.inputs<>'[]'::jsonb then raise exception 'Full receipt reversal requires no manual allocation inputs';end if;
  new.delta_fils:=-r.amount_fils;
  for a in select x.invoice_id,x.invoice_number,x.project_id,sum(x.amount_fils)::bigint amount from public.erp_allocations x where x.company_id=r.company_id and x.receipt_id=r.id group by x.invoice_id,x.invoice_number,x.project_id having sum(x.amount_fils)<>0 order by x.invoice_id loop
   if a.amount<0 then raise exception 'Negative active allocation';end if;
   result:=result||jsonb_build_array(jsonb_build_object('invoice_id',a.invoice_id,'invoice_number',a.invoice_number,'project_id',a.project_id,'amount_fils',-a.amount));
  end loop;
 elsif new.kind='unallocate' then
  if jsonb_array_length(new.inputs) not between 1 and 200 then raise exception 'Choose allocations to release';end if;
  for item in select value from jsonb_array_elements(new.inputs) loop
   iid:=(item->>'invoice_id')::uuid;amount:=(item->>'amount_fils')::bigint;
   if iid is null or amount is null or amount<=0 or iid=any(seen) then raise exception 'Invalid or duplicate release';end if;
   seen:=array_append(seen,iid);
   select coalesce(sum(x.amount_fils),0)::bigint into prior from public.erp_allocations x where x.company_id=r.company_id and x.receipt_id=r.id and x.invoice_id=iid;
   if amount>prior then raise exception 'Release exceeds current allocation';end if;
   select i.invoice_number,i.project_id into a from public.erp_invoices i where i.company_id=r.company_id and i.id=iid;
   if not found then raise exception 'Invoice not found';end if;
   result:=result||jsonb_build_array(jsonb_build_object('invoice_id',iid,'invoice_number',a.invoice_number,'project_id',a.project_id,'amount_fils',-amount));
  end loop;
 else raise exception 'Invalid correction type';end if;
 new.lines:=result;return new;
end;
$$;
create function erp_private.invoice_credit_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare i public.erp_invoices%rowtype; cid uuid; paid bigint;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 select * into i from public.erp_invoices x where x.id=new.invoice_id and x.company_id=new.company_id and x.status='issued';
 if not found then raise exception 'Issued invoice required';end if;
 select p.customer_id into cid from public.erp_projects p where p.company_id=i.company_id and p.id=i.project_id for update;
 perform 1 from public.erp_customers c where c.company_id=i.company_id and c.id=cid for update;
 if exists(select 1 from public.erp_invoice_credits c where c.company_id=i.company_id and c.invoice_id=i.id) then raise exception 'Invoice already fully credited';end if;
 select coalesce(sum(a.amount_fils),0)::bigint into paid from public.erp_allocations a where a.company_id=i.company_id and a.invoice_id=i.id;
 if paid<>0 then raise exception 'Release existing allocations to customer credit before full invoice credit';end if;
 new.project_id:=i.project_id;new.credit_number:=i.invoice_number||'-CN1';new.credit_date:=(now() at time zone 'Asia/Dubai')::date;
 new.net_fils:=i.net_fils;new.vat_fils:=i.vat_fils;new.total_fils:=i.total_fils;new.invoice_snapshot:=to_jsonb(i);new.created_by:=auth.uid();
 return new;
end;
$$;
revoke all on function erp_private.receipt_correction_guard(),erp_private.invoice_credit_guard() from public,anon,authenticated;
create trigger erp_receipt_correction_guard before insert on public.erp_receipt_corrections for each row execute function erp_private.receipt_correction_guard();
create trigger erp_invoice_credit_guard before insert on public.erp_invoice_credits for each row execute function erp_private.invoice_credit_guard();
drop index public.erp_receipts_reference_unique;
create index erp_receipts_reference_lookup on public.erp_receipts(company_id,method,lower(trim(reference))) where method in ('bank_transfer','cheque') and trim(reference)<>'';
create or replace function erp_private.receipt_guard() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501'; end if;
 perform 1 from public.erp_customers c where c.id=new.customer_id and c.company_id=new.company_id for update;
 if not found then raise exception 'Customer not found';end if;
 if new.received_date> (now() at time zone 'Asia/Dubai')::date or new.received_date<date '2000-01-01' then raise exception 'Invalid receipt date';end if;
 if new.method in ('bank_transfer','cheque') and trim(new.reference)='' then raise exception 'Payment reference required';end if;
 if new.method in ('bank_transfer','cheque') then
  perform pg_advisory_xact_lock(hashtextextended('erp_receipt_ref:'||new.company_id||':'||new.method||':'||lower(trim(new.reference)),0));
  if exists(select 1 from public.erp_receipts r where r.company_id=new.company_id and r.method=new.method and lower(trim(r.reference))=lower(trim(new.reference)) and not exists(select 1 from public.erp_receipt_corrections c where c.company_id=r.company_id and c.receipt_id=r.id and c.kind='void')) then raise exception 'Duplicate active payment reference' using errcode='23505';end if;
 end if;
 if jsonb_typeof(new.initial_inputs) is distinct from 'array' or jsonb_array_length(new.initial_inputs)>200 then raise exception 'Invalid allocation list';end if;
 new.receipt_number:=erp_private.allocate_document_number(new.company_id,'receipt',extract(year from now() at time zone 'Asia/Dubai')::int);
 select to_jsonb(c) into new.company_snapshot from public.erp_company c where c.id=new.company_id;
 select to_jsonb(c) into new.customer_snapshot from public.erp_customers c where c.id=new.customer_id and c.company_id=new.company_id;
 new.created_by:=auth.uid();return new;
end;
$$;
create or replace function erp_private.receipt_batch_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare r public.erp_receipts%rowtype; i public.erp_invoices%rowtype; item jsonb; iid uuid; amount bigint; prior bigint; sum_amount bigint:=0; receipt_prior bigint; seen uuid[]:='{}'; result jsonb:='[]'; p_customer uuid; effective_date date;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 select * into r from public.erp_receipts x where x.id=new.receipt_id and x.company_id=new.company_id;
 if not found then raise exception 'Receipt not found';end if;
 perform 1 from public.erp_customers c where c.id=r.customer_id and c.company_id=r.company_id for update;
 if exists(select 1 from public.erp_receipt_corrections c where c.company_id=r.company_id and c.receipt_id=r.id and c.kind='void') then raise exception 'Receipt reversed';end if;
 if jsonb_typeof(new.inputs) is distinct from 'array' or jsonb_array_length(new.inputs) not between 1 and 200 then raise exception 'Enter 1 to 200 allocations';end if;
 select coalesce(sum(a.amount_fils),0) into receipt_prior from public.erp_allocations a where a.company_id=r.company_id and a.receipt_id=r.id;
 new.allocation_date:=case when new.id=r.id then r.received_date else (now() at time zone 'Asia/Dubai')::date end;
 if new.id=r.id and new.inputs is distinct from r.initial_inputs then raise exception 'Initial allocation mismatch';end if;
 for item in select value from jsonb_array_elements(new.inputs) loop
  iid:=(item->>'invoice_id')::uuid;amount:=(item->>'amount_fils')::bigint;
  if iid is null or amount is null or amount<=0 or amount>1000000000000 or iid=any(seen) then raise exception 'Invalid or duplicate allocation';end if;
  seen:=array_append(seen,iid);
  select * into i from public.erp_invoices x where x.id=iid and x.company_id=r.company_id and x.status='issued';
  if not found then raise exception 'Issued invoice required';end if;
  if exists(select 1 from public.erp_invoice_credits c where c.company_id=i.company_id and c.invoice_id=i.id) then raise exception 'Invoice fully credited';end if;
  select p.customer_id into p_customer from public.erp_projects p where p.id=i.project_id and p.company_id=i.company_id;
  if p_customer is distinct from r.customer_id then raise exception 'Invoice belongs to another customer';end if;
  select coalesce(sum(a.amount_fils),0) into prior from public.erp_allocations a where a.company_id=r.company_id and a.invoice_id=iid;
  if prior+amount>i.total_fils then raise exception 'Allocation exceeds outstanding invoice balance';end if;
  sum_amount:=sum_amount+amount;
  effective_date:=greatest(new.allocation_date,(i.issued_at at time zone 'Asia/Dubai')::date);
  result:=result||jsonb_build_array(jsonb_build_object('invoice_id',iid,'invoice_number',i.invoice_number,'project_id',i.project_id,'amount_fils',amount,'effective_date',effective_date));
 end loop;
 if receipt_prior+sum_amount>r.amount_fils then raise exception 'Allocation exceeds available receipt credit';end if;
 new.lines:=result;new.total_fils:=sum_amount;new.created_by:=auth.uid();return new;
end;
$$;
create or replace function erp_private.invoice_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare
 q public.erp_quotes%rowtype; line jsonb; input jsonb; results jsonb:='[]'::jsonb; line_no integer;
 base bigint; prior bigint; charge bigint; current_net bigint:=0; prior_net bigint; current_vat bigint:=0; line_vat bigint;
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
 if exists(select 1 from public.erp_invoices i where i.company_id=q.company_id and i.family_id=q.family_id and i.status='issued' and not exists(select 1 from public.erp_invoice_credits c where c.company_id=i.company_id and c.invoice_id=i.id) and i.quote_id<>q.id) then raise exception 'Revision after billing requires controlled contract amendment'; end if;
 if new.billing_mode='installment' and new.installment_percent<=0 then raise exception 'Enter installment percentage'; end if;
 if new.billing_mode<>'installment' and new.installment_percent<>0 then raise exception 'Unexpected installment percentage'; end if;
 if jsonb_typeof(new.inputs) is distinct from 'array' then raise exception 'Invalid billing inputs'; end if;
 input_count:=jsonb_array_length(new.inputs);
 if new.billing_mode='items' and input_count<>jsonb_array_length(q.lines) then raise exception 'One billing input per quotation item required'; end if;
 if new.billing_mode<>'items' and input_count<>0 then raise exception 'Unexpected item inputs'; end if;
 select coalesce(sum(i.net_fils),0) into prior_net from public.erp_invoices i where i.company_id=q.company_id and i.family_id=q.family_id and i.status='issued' and not exists(select 1 from public.erp_invoice_credits c where c.company_id=i.company_id and c.invoice_id=i.id);
 for line in select value from jsonb_array_elements(q.lines) loop
  line_no:=(line->>'line_no')::integer;base:=(line->>'net_fils')::bigint;
  select coalesce(sum((l.value->>'charge_fils')::bigint),0) into prior
  from public.erp_invoices i cross join lateral jsonb_array_elements(i.lines) l
  where i.company_id=q.company_id and i.family_id=q.family_id and i.status='issued' and not exists(select 1 from public.erp_invoice_credits c where c.company_id=i.company_id and c.invoice_id=i.id) and (l.value->>'line_no')::integer=line_no;
  select (l.value->>'work_percent')::numeric into prev_work
  from public.erp_invoices i cross join lateral jsonb_array_elements(i.lines) l
  where i.company_id=q.company_id and i.family_id=q.family_id and i.status='issued' and not exists(select 1 from public.erp_invoice_credits c where c.company_id=i.company_id and c.invoice_id=i.id) and (l.value->>'line_no')::integer=line_no and l.value->>'work_percent' is not null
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
  line_vat:=round(charge::numeric*0.05)::bigint;
  current_vat:=current_vat+line_vat;
  results:=results||jsonb_build_array(line||jsonb_build_object('contract_fils',base,'previous_billed_fils',prior,'previous_work_percent',prev_work,'work_percent',work,'billing_mode',mode,'charge_fils',charge,'line_vat_fils',line_vat,'remaining_fils',base-prior-charge));
 end loop;
 if current_net+prior_net>q.net_fils or current_net<=0 then raise exception 'Invoice must have positive value within remaining contract'; end if;
 if tg_op='UPDATE' and new.status='issued' then
  if (new.billing_mode,new.installment_percent,new.inputs,new.subject,new.notes,new.supply_date) is distinct from (old.billing_mode,old.installment_percent,old.inputs,old.subject,old.notes,old.supply_date) then raise exception 'Save edits before issuing'; end if;
  if old.lines is distinct from results or old.net_fils<>current_net or old.vat_fils<>current_vat then raise exception 'Billing changed; refresh and save draft again before issue'; end if;
  select to_jsonb(c) into new.company_snapshot from public.erp_company c where c.id=new.company_id;
  select to_jsonb(p),to_jsonb(c) into new.project_snapshot,new.customer_snapshot from public.erp_projects p join public.erp_customers c on c.id=p.customer_id and c.company_id=p.company_id where p.id=new.project_id and p.company_id=new.company_id;
  if new.kind='tax_invoice' and (coalesce(new.company_snapshot->>'trn','')='' or trim(coalesce(new.company_snapshot->>'address',''))='' or new.supply_date is null) then raise exception 'Tax invoice requires company TRN, address and supply date'; end if;
  new.invoice_number:=erp_private.allocate_document_number(new.company_id,'invoice',extract(year from now() at time zone 'Asia/Dubai')::integer);
  new.issued_at:=now();
 end if;
 new.prior_net_fils:=prior_net;new.net_fils:=current_net;new.vat_fils:=current_vat;new.total_fils:=current_net+current_vat;new.lines:=results;new.updated_at:=now();
 return new;
end;
$$;

create or replace function public.erp_statement(p_company integer,p_customer uuid,p_project uuid,p_start date,p_end date) returns jsonb language sql stable security invoker set search_path='' as $$
with authorized as (
 select c.id from public.erp_customers c where c.company_id=p_company and c.id=p_customer and p_start<=p_end
 and (p_project is null or exists(select 1 from public.erp_projects p where p.company_id=p_company and p.customer_id=p_customer and p.id=p_project))
), ledger as (
 select i.day as entry_date,i.reference,i.description,greatest(i.total_fils,0) as debit_fils,greatest(-i.total_fils,0) as credit_fils,i.event_id::text as sort_id
 from public.erp_invoice_movements i join public.erp_projects p on p.id=i.project_id and p.company_id=i.company_id join authorized c on c.id=p.customer_id where i.company_id=p_company and (p_project is null or i.project_id=p_project)
 union all
 select r.day,r.reference,r.description,greatest(-r.amount_fils,0),greatest(r.amount_fils,0),r.event_id::text from public.erp_receipt_movements r join authorized c on c.id=r.customer_id where r.company_id=p_company and p_project is null
 union all
 select a.effective_date,coalesce(x.correction_number,r.receipt_number),case when a.amount_fils<0 then 'Released allocation - ' else 'Allocated payment - ' end||a.invoice_number,greatest(-a.amount_fils,0),greatest(a.amount_fils,0),a.batch_id::text||a.invoice_id::text
 from public.erp_allocations a join public.erp_receipts r on r.id=a.receipt_id and r.company_id=a.company_id join authorized c on c.id=r.customer_id
 left join public.erp_receipt_corrections x on x.id=a.batch_id and x.company_id=a.company_id and a.event_kind<>'allocation'
 where a.company_id=p_company and p_project is not null and a.project_id=p_project
), opening as (select coalesce(sum(debit_fils-credit_fils),0)::bigint as amount from ledger where entry_date<p_start),
 period as (select * from ledger where entry_date between p_start and p_end),
 totals as (select coalesce(sum(debit_fils),0)::bigint as debit,coalesce(sum(credit_fils),0)::bigint as credit from period)
select case when not exists(select 1 from authorized) then null else jsonb_build_object('opening_fils',opening.amount,'debit_fils',totals.debit,'credit_fils',totals.credit,'closing_fils',opening.amount+totals.debit-totals.credit,'entries',coalesce((select jsonb_agg(to_jsonb(period) order by entry_date,reference,sort_id) from period),'[]'::jsonb)) end from opening,totals;
$$;
create or replace function public.erp_financial_report(p_company integer,p_start date,p_end date)
returns jsonb language sql stable security invoker set search_path='' as $$
with authorized as (
 select id from public.erp_company where id=p_company and p_start is not null and p_end is not null
 and p_start<=p_end and p_end-p_start<=731 and p_end<=(now() at time zone 'Asia/Dubai')::date
), approved as (
 select distinct on(q.family_id) q.id,q.family_id,q.project_id,q.kind,q.net_fils,q.total_fils
 from public.erp_quotes q join authorized a on a.id=q.company_id
 where q.status='approved' order by q.family_id,q.revision desc
), inv as (
 select i.event_id as id,i.project_id,i.kind,i.net_fils,i.vat_fils,i.total_fils,i.day
 from public.erp_invoice_movements i join authorized a on a.id=i.company_id
), rec as (
 select r.event_id as id,r.customer_id,r.amount_fils,r.day from public.erp_receipt_movements r join authorized a on a.id=r.company_id
), exp as (
 select e.id,e.kind,e.net_fils,e.vat_fils,e.gross_fils,e.recoverable_vat_fils,e.gross_fils-e.recoverable_vat_fils as cost_fils,
 e.unallocated_net_fils+e.unallocated_vat_fils-e.unallocated_recoverable_fils as unallocated_cost_fils,e.expense_date as day
 from public.erp_expenses e join authorized a on a.id=e.company_id
), allocation as (
 select l.project_id,l.invoice_id,l.receipt_id,l.amount_fils,l.effective_date as day
 from public.erp_allocations l join authorized a on a.id=l.company_id
), project_cost as (
 select l.project_id,l.cost_fils from public.erp_project_material_costs l join authorized a on a.id=l.company_id
), p_contract as (
 select project_id,sum(net_fils) contract_net_fils,sum(total_fils) contract_gross_fils,
 coalesce(sum(net_fils) filter(where kind='variation'),0) variation_net_fils from approved group by project_id
), p_invoice as (
 select project_id,sum(net_fils) billed_net_fils,sum(total_fils) billed_gross_fils from inv group by project_id
), p_paid as (
 select project_id,sum(amount_fils) allocated_fils from allocation group by project_id
), p_cost as (
 select project_id,sum(cost_fils) material_cost_fils from project_cost group by project_id
), project_report as (
 select p.id,p.project_number,p.name,p.status,c.name as customer,
 coalesce(q.contract_net_fils,0)::bigint as contract_net_fils,coalesce(q.contract_gross_fils,0)::bigint as contract_gross_fils,
 coalesce(q.variation_net_fils,0)::bigint as variation_net_fils,coalesce(i.billed_net_fils,0)::bigint as billed_net_fils,
 coalesce(i.billed_gross_fils,0)::bigint as billed_gross_fils,coalesce(a.allocated_fils,0)::bigint as allocated_fils,
 (coalesce(i.billed_gross_fils,0)-coalesce(a.allocated_fils,0))::bigint as outstanding_fils,
 (coalesce(q.contract_net_fils,0)-coalesce(i.billed_net_fils,0))::bigint as unbilled_net_fils,
 coalesce(e.material_cost_fils,0)::bigint as material_cost_fils,
 (coalesce(i.billed_net_fils,0)-coalesce(e.material_cost_fils,0))::bigint as billed_material_margin_fils
 from public.erp_projects p join authorized x on x.id=p.company_id join public.erp_customers c on c.id=p.customer_id and c.company_id=p.company_id
 left join p_contract q on q.project_id=p.id left join p_invoice i on i.project_id=p.id
 left join p_paid a on a.project_id=p.id left join p_cost e on e.project_id=p.id
), customer_report as (
 select c.id,c.name,coalesce(i.billed,0)::bigint as billed_gross_fils,coalesce(r.received,0)::bigint as received_fils,
 coalesce(i.paid,0)::bigint as allocated_fils,(coalesce(i.billed,0)-coalesce(i.paid,0))::bigint as invoice_outstanding_fils,
 (coalesce(r.received,0)-coalesce(i.paid,0))::bigint as credit_fils,
 (coalesce(i.billed,0)-coalesce(r.received,0))::bigint as account_balance_fils
 from public.erp_customers c join authorized x on x.id=c.company_id
 left join lateral(select sum(b.effective_total_fils) billed,sum(b.paid_fils) paid from public.erp_invoice_balances b where b.company_id=c.company_id and b.customer_id=c.id) i on true
 left join lateral(select sum(r.amount_fils) received from rec r where r.customer_id=c.id) r on true
), pi as (select * from inv where day between p_start and p_end),
 pr as (select * from rec where day between p_start and p_end),
 pe as (select * from exp where day between p_start and p_end),
 month_series as (select generate_series(date_trunc('month',p_start::timestamp),date_trunc('month',p_end::timestamp),interval '1 month')::date as month from authorized),
 monthly as (
 select m.month,
 coalesce((select sum(net_fils) from pi where date_trunc('month',day::timestamp)::date=m.month),0)::bigint as billed_net_fils,
 coalesce((select sum(amount_fils) from pr where date_trunc('month',day::timestamp)::date=m.month),0)::bigint as received_fils,
 coalesce((select sum(cost_fils) from pe where date_trunc('month',day::timestamp)::date=m.month),0)::bigint as expense_cost_fils
 from month_series m
)
select case when not exists(select 1 from authorized) then null else jsonb_build_object(
 'company_id',p_company,'start',p_start,'end',p_end,'generated_at',now(),
 'current',(select jsonb_build_object(
 'project_count',count(*),'ongoing_count',count(*) filter(where status='ongoing'),
 'contract_net_fils',coalesce(sum(contract_net_fils),0),'contract_gross_fils',coalesce(sum(contract_gross_fils),0),
 'billed_net_fils',coalesce(sum(billed_net_fils),0),'billed_gross_fils',coalesce(sum(billed_gross_fils),0),
 'allocated_fils',coalesce(sum(allocated_fils),0),'outstanding_fils',coalesce(sum(outstanding_fils),0),
 'unbilled_net_fils',coalesce(sum(unbilled_net_fils),0),'material_cost_fils',coalesce(sum(material_cost_fils),0),
 'received_fils',(select coalesce(sum(amount_fils),0) from rec),
 'credit_fils',(select coalesce(sum(amount_fils),0) from rec)-(select coalesce(sum(amount_fils),0) from allocation),
 'unallocated_material_cost_fils',(select coalesce(sum(unallocated_cost_fils),0) from exp where kind='material')
 ) from project_report),
 'period',jsonb_build_object(
 'billed_net_fils',(select coalesce(sum(net_fils),0) from pi),'billed_gross_fils',(select coalesce(sum(total_fils),0) from pi),
 'received_fils',(select coalesce(sum(amount_fils),0) from pr),
 'admin_cost_fils',(select coalesce(sum(cost_fils),0) from pe where kind='admin'),
 'material_purchase_cost_fils',(select coalesce(sum(cost_fils),0) from pe where kind='material'),
 'expense_gross_fils',(select coalesce(sum(gross_fils),0) from pe),
 'recorded_result_fils',(select coalesce(sum(net_fils),0) from pi)-(select coalesce(sum(cost_fils),0) from pe),
 'invoice_vat_fils',(select coalesce(sum(vat_fils),0) from pi where kind='invoice'),
 'tax_invoice_vat_fils',(select coalesce(sum(vat_fils),0) from pi where kind='tax_invoice'),
 'purchase_vat_fils',(select coalesce(sum(vat_fils),0) from pe),
 'marked_recoverable_vat_fils',(select coalesce(sum(recoverable_vat_fils),0) from pe)
 ),
 'projects',coalesce((select jsonb_agg(to_jsonb(p) order by p.project_number) from project_report p),'[]'::jsonb),
 'customers',coalesce((select jsonb_agg(to_jsonb(c) order by c.name,c.id) from customer_report c),'[]'::jsonb),
 'months',coalesce((select jsonb_agg(to_jsonb(m) order by m.month) from monthly m),'[]'::jsonb)
 ) end;
$$;

commit;
