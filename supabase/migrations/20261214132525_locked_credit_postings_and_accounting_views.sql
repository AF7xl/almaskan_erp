begin;
create function public.erp_live_credit_posting_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $$select false$$;
revoke all on function public.erp_live_credit_posting_enabled() from public,anon,authenticated,service_role;
create table public.erp_einvoice_credit_postings(
 draft_id uuid primary key references public.erp_einvoice_credit_issuances(draft_id),
 company_id integer not null references public.erp_company(id),
 invoice_id uuid not null references public.erp_invoices(id),
 project_id uuid not null references public.erp_projects(id),
 credit_note_number text not null,
 document_id text not null unique,
 observation_id uuid not null unique references public.erp_einvoice_credit_observations(id),
 credit_date date not null,
 net_fils bigint not null check(net_fils>0),
 vat_fils bigint not null check(vat_fils>=0),
 total_fils bigint generated always as(net_fils+vat_fils) stored,
 posted_by uuid not null,
 posted_at timestamptz not null default clock_timestamp(),
 unique(company_id,credit_note_number)
);
create index credit_postings_invoice_idx on public.erp_einvoice_credit_postings(company_id,invoice_id);
alter table public.erp_einvoice_credit_postings enable row level security;
revoke all on public.erp_einvoice_credit_postings from public,anon,authenticated,service_role;
grant select(draft_id,company_id,invoice_id,project_id,credit_note_number,credit_date,net_fils,vat_fils,total_fils) on public.erp_einvoice_credit_postings to authenticated,service_role;
create policy electronic_credit_posting_read on public.erp_einvoice_credit_postings for select to authenticated using(exists(select 1 from public.erp_company_access a where a.company_id=erp_einvoice_credit_postings.company_id and a.user_id=(select auth.uid())));
create trigger credit_posting_immutable before update or delete on public.erp_einvoice_credit_postings for each row execute function public.erp_live_evidence_immutable();
create function public.erp_post_einvoice_credit(p_company integer,p_user uuid,p_draft uuid,p_observation uuid)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare d public.erp_einvoice_credit_drafts%rowtype; q public.erp_einvoice_credit_issuances%rowtype; o public.erp_einvoice_credit_observations%rowtype; i public.erp_invoices%rowtype; p public.erp_einvoice_credit_postings%rowtype; customer uuid; paid bigint; prior_net bigint; prior_vat bigint;
begin
 if not public.erp_live_credit_posting_enabled() or not public.erp_live_credit_issue_enabled() or not public.erp_live_submission_release_enabled() then raise exception 'Electronic credit posting locked' using errcode='42501';end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 select * into d from public.erp_einvoice_credit_drafts where id=p_draft and company_id=p_company;
 if not found then raise exception 'Credit unavailable' using errcode='22023';end if;
 select * into strict i from public.erp_invoices where id=d.original_invoice_id and company_id=p_company;
 select customer_id into strict customer from public.erp_projects where id=i.project_id and company_id=p_company for update;
 perform 1 from public.erp_customers where id=customer and company_id=p_company for update;
 if not found then raise exception 'Customer unavailable' using errcode='22023';end if;
 perform 1 from public.erp_einvoice_live_submissions where id=d.original_submission_id and company_id=p_company and status='accepted' and document_id=d.original_document_id for update;
 if not found then raise exception 'Original submission unavailable' using errcode='22023';end if;
 select * into p from public.erp_einvoice_credit_postings where draft_id=p_draft and company_id=p_company;
 if found then return jsonb_build_object('status','posted','draft_id',p.draft_id,'total_fils',p.total_fils);end if;
 select * into q from public.erp_einvoice_credit_issuances where draft_id=p_draft and company_id=p_company for update;
 if not found or q.status<>'accepted' or q.document_id is null then raise exception 'Credit not reconciled' using errcode='22023';end if;
 select * into o from public.erp_einvoice_credit_observations where draft_id=p_draft and document_id=q.document_id order by observed_at desc,id desc limit 1;
 if not found or o.id is distinct from p_observation or o.delivery_status<>'delivered_confirmed' or o.reporting_status<>'reported' then raise exception 'Latest credit delivery and reporting must be verified' using errcode='22023';end if;
 if i.status<>'issued' or i.kind<>'tax_invoice' or i.net_fils<>d.original_net_fils or i.vat_fils<>d.original_vat_fils or i.total_fils<>i.net_fils+i.vat_fils or exists(select 1 from public.erp_invoice_credits c where c.company_id=p_company and c.invoice_id=i.id) or exists(select 1 from public.erp_record_removals z where z.company_id=p_company and z.entity='erp_invoices' and z.record_id=i.id) then raise exception 'Original accounting evidence changed' using errcode='22023';end if;
 select coalesce(sum(x.net_fils),0),coalesce(sum(x.vat_fils),0) into prior_net,prior_vat from public.erp_einvoice_credit_postings x where x.company_id=p_company and x.invoice_id=i.id;
 if prior_net<>d.previous_credit_net_fils or prior_vat<>d.previous_credit_vat_fils or prior_net+d.net_fils>i.net_fils or prior_vat+d.vat_fils>i.vat_fils then raise exception 'Earlier credit posting or balance mismatch' using errcode='22023';end if;
 select coalesce(sum(x.amount_fils),0) into paid from public.erp_allocations x where x.company_id=p_company and x.invoice_id=i.id;
 if paid<0 or paid>i.total_fils-prior_net-prior_vat-d.total_fils then raise exception 'Release excess payment allocation before posting' using errcode='22023';end if;
 insert into public.erp_einvoice_credit_postings(draft_id,company_id,invoice_id,project_id,credit_note_number,document_id,observation_id,credit_date,net_fils,vat_fils,posted_by)
 values(d.id,p_company,i.id,i.project_id,q.credit_note_number,q.document_id,o.id,q.issue_date,d.net_fils,d.vat_fils,p_user) returning * into p;
 return jsonb_build_object('status','posted','draft_id',p.draft_id,'total_fils',p.total_fils);
end $$;
revoke all on function public.erp_post_einvoice_credit(integer,uuid,uuid,uuid) from public,anon,authenticated,service_role;
create or replace view public.erp_invoice_balances with(security_invoker=true) as
select i.id,i.company_id,i.project_id,p.customer_id,i.invoice_number,i.kind,i.subject,i.issued_at,i.total_fils,
coalesce(a.paid,0)::bigint as paid_fils,
(i.total_fils-coalesce(c.total_fils,0)-coalesce(e.total,0)-coalesce(a.paid,0))::bigint as outstanding_fils,
(coalesce(c.total_fils,0)+coalesce(e.total,0))::bigint as credited_fils,
(i.total_fils-coalesce(c.total_fils,0)-coalesce(e.total,0))::bigint as effective_total_fils,
coalesce(c.credit_number,case when e.total=i.total_fils then e.last_number else null end) as credit_number
from public.erp_invoices i join public.erp_projects p on p.id=i.project_id and p.company_id=i.company_id
left join public.erp_invoice_credits c on c.company_id=i.company_id and c.invoice_id=i.id
left join lateral(select sum(x.amount_fils) paid from public.erp_allocations x where x.company_id=i.company_id and x.invoice_id=i.id) a on true
left join lateral(select sum(x.total_fils)::bigint total,max(x.credit_note_number) last_number from public.erp_einvoice_credit_postings x where x.company_id=i.company_id and x.invoice_id=i.id) e on true
where i.status='issued';
create or replace view public.erp_invoice_movements with(security_invoker=true) as
select i.company_id,i.project_id,i.id as invoice_id,i.id as event_id,i.kind,i.invoice_number as reference,i.subject as description,i.net_fils,i.vat_fils,i.total_fils,(i.issued_at at time zone 'Asia/Dubai')::date as day
from public.erp_invoices i where i.status='issued'
union all
select c.company_id,c.project_id,c.invoice_id,c.id,i.kind,c.credit_number,'Full credit - '||i.invoice_number,-c.net_fils,-c.vat_fils,-c.total_fils,c.credit_date from public.erp_invoice_credits c join public.erp_invoices i on i.id=c.invoice_id and i.company_id=c.company_id
union all
select e.company_id,e.project_id,e.invoice_id,e.draft_id,i.kind,e.credit_note_number,'Electronic credit - '||i.invoice_number,-e.net_fils,-e.vat_fils,-e.total_fils,e.credit_date from public.erp_einvoice_credit_postings e join public.erp_invoices i on i.id=e.invoice_id and i.company_id=e.company_id;
CREATE OR REPLACE FUNCTION erp_private.receipt_batch_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  if prior+amount>i.total_fils-coalesce((select sum(p.total_fils) from public.erp_einvoice_credit_postings p where p.company_id=i.company_id and p.invoice_id=i.id),0) then raise exception 'Allocation exceeds outstanding invoice balance';end if;
  sum_amount:=sum_amount+amount;
  effective_date:=greatest(new.allocation_date,(i.issued_at at time zone 'Asia/Dubai')::date);
  result:=result||jsonb_build_array(jsonb_build_object('invoice_id',iid,'invoice_number',i.invoice_number,'project_id',i.project_id,'amount_fils',amount,'effective_date',effective_date));
 end loop;
 if receipt_prior+sum_amount>r.amount_fils then raise exception 'Allocation exceeds available receipt credit';end if;
 new.lines:=result;new.total_fils:=sum_amount;new.created_by:=auth.uid();return new;
end;
$function$
;
create function erp_private.block_credit_adjusted_contract_issue() returns trigger language plpgsql security definer set search_path=pg_catalog as $$
begin
 if new.status='issued' and new.quote_id is not null and exists(select 1 from public.erp_einvoice_credit_postings e join public.erp_invoices i on i.id=e.invoice_id and i.company_id=e.company_id where i.company_id=new.company_id and i.family_id=new.family_id) then raise exception 'Credit-adjusted contract requires controlled billing review' using errcode='22023';end if;
 return new;
end $$;
revoke all on function erp_private.block_credit_adjusted_contract_issue() from public,anon,authenticated,service_role;
create trigger zzz_block_credit_adjusted_contract_issue before update on public.erp_invoices for each row execute function erp_private.block_credit_adjusted_contract_issue();
commit;