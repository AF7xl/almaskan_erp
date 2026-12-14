begin;
create function public.erp_incoming_accounting_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $$select false$$;
revoke all on function public.erp_incoming_accounting_enabled() from public,anon,authenticated,service_role;
create table public.erp_incoming_vat_reviews(
 document_id uuid primary key references public.erp_incoming_documents(id),
 company_id integer not null references public.erp_company(id),
 reviewed_by uuid not null,
 evidence_sha256 text not null check(evidence_sha256 ~ '^[0-9a-f]{64}$'),
 recoverable_fils bigint not null check(recoverable_fils>=0),
 evidence_reference text not null check(length(btrim(evidence_reference)) between 8 and 800),
 supply_verified boolean not null check(supply_verified),
 tax_period_confirmed boolean not null,
 payment_intention_confirmed boolean not null,
 reviewed_at timestamptz not null default clock_timestamp(),
 check(recoverable_fils=0 or (tax_period_confirmed and payment_intention_confirmed))
);
create table public.erp_incoming_postings(
 document_id uuid primary key references public.erp_incoming_documents(id),
 company_id integer not null references public.erp_company(id),
 expense_id uuid not null unique references public.erp_expenses(id),
 posted_by uuid not null,
 posted_at timestamptz not null default clock_timestamp()
);
create table public.erp_supplier_payment_entries(
 id uuid primary key default gen_random_uuid(),
 document_id uuid not null references public.erp_incoming_postings(document_id),
 company_id integer not null references public.erp_company(id),
 request_id uuid not null,
 amount_fils bigint not null check(amount_fils>0),
 payment_date date not null,
 reference text not null check(length(btrim(reference)) between 3 and 150),
 recorded_by uuid not null,
 recorded_at timestamptz not null default clock_timestamp(),
 unique(company_id,request_id)
);
create unique index supplier_payment_reference_unique on public.erp_supplier_payment_entries(document_id,lower(btrim(reference)));
create table public.erp_supplier_payment_reversals(
 payment_id uuid primary key references public.erp_supplier_payment_entries(id),
 company_id integer not null references public.erp_company(id),
 reason text not null check(length(btrim(reason)) between 8 and 800),
 reversed_by uuid not null,
 reversed_at timestamptz not null default clock_timestamp()
);
alter table public.erp_incoming_vat_reviews enable row level security;
alter table public.erp_incoming_postings enable row level security;
alter table public.erp_supplier_payment_entries enable row level security;
alter table public.erp_supplier_payment_reversals enable row level security;
revoke all on public.erp_incoming_vat_reviews,public.erp_incoming_postings,public.erp_supplier_payment_entries,public.erp_supplier_payment_reversals from public,anon,authenticated,service_role;
create trigger incoming_vat_review_immutable before update or delete on public.erp_incoming_vat_reviews for each row execute function public.erp_live_evidence_immutable();
create trigger incoming_posting_immutable before update or delete on public.erp_incoming_postings for each row execute function public.erp_live_evidence_immutable();
create trigger supplier_payment_immutable before update or delete on public.erp_supplier_payment_entries for each row execute function public.erp_live_evidence_immutable();
create trigger supplier_payment_reversal_immutable before update or delete on public.erp_supplier_payment_reversals for each row execute function public.erp_live_evidence_immutable();
create function public.erp_incoming_accounting_access(p_company integer,p_user uuid) returns boolean language sql security invoker set search_path=pg_catalog as $$
 select public.erp_incoming_release_enabled() and public.erp_incoming_accounting_enabled() and exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin')
$$;
revoke all on function public.erp_incoming_accounting_access(integer,uuid) from public,anon,authenticated,service_role;
-- Independently reviewed tax treatment. Receiving a document never claims VAT.
create function public.erp_review_incoming_vat(p_company integer,p_user uuid,p_document uuid,p_hash text,p_recoverable bigint,p_reference text,p_supply boolean,p_period boolean,p_payment boolean) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare d public.erp_incoming_documents%rowtype;r public.erp_incoming_reviews%rowtype;v public.erp_incoming_vat_reviews%rowtype;
begin
 if not public.erp_incoming_accounting_access(p_company,p_user) then raise exception 'Incoming accounting locked' using errcode='42501';end if;
 select * into d from public.erp_incoming_documents where company_id=p_company and id=p_document for update;
 if not found or d.evidence_sha256 is distinct from p_hash or p_recoverable is null or p_recoverable not between 0 and d.vat_fils or p_supply is distinct from true or (p_recoverable>0 and (p_period is distinct from true or p_payment is distinct from true or d.due_date is null)) then raise exception 'VAT evidence incomplete' using errcode='22023';end if;
 select * into r from public.erp_incoming_reviews where document_id=d.id and company_id=p_company and decision='approved_for_accounting_review';
 if not found or r.reviewed_by=p_user then raise exception 'Independent tax review required' using errcode='42501';end if;
 select * into v from public.erp_incoming_vat_reviews where document_id=d.id;
 if found then
  if (v.reviewed_by,v.recoverable_fils,v.evidence_reference,v.supply_verified,v.tax_period_confirmed,v.payment_intention_confirmed) is distinct from (p_user,p_recoverable,btrim(p_reference),p_supply,p_period,p_payment) then raise exception 'VAT review immutable' using errcode='22023';end if;
 else
  insert into public.erp_incoming_vat_reviews(document_id,company_id,reviewed_by,evidence_sha256,recoverable_fils,evidence_reference,supply_verified,tax_period_confirmed,payment_intention_confirmed) values(d.id,p_company,p_user,p_hash,p_recoverable,btrim(p_reference),p_supply,p_period,p_payment);
 end if;
 return jsonb_build_object('status','vat_reviewed','id',d.id,'recoverable_fils',p_recoverable,'financial_posted',false);
end $$;
revoke all on function public.erp_review_incoming_vat(integer,uuid,uuid,text,bigint,text,boolean,boolean,boolean) from public,anon,authenticated,service_role;
-- Serialize manual expenses and imported expense posting per company. Protect
-- imported source documents from the legacy correction/void path.
create function erp_private.incoming_expense_guard() returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare c integer;
begin
 c:=case when tg_op='DELETE' then old.company_id else new.company_id end;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=c and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 perform pg_advisory_xact_lock(16716,c);
 if tg_op<>'INSERT' and exists(select 1 from public.erp_incoming_postings p where p.expense_id=old.id and p.company_id=c) then raise exception 'Imported expense requires controlled electronic correction' using errcode='22023';end if;
 if tg_op='DELETE' then return old;end if;
 if exists(select 1 from public.erp_incoming_postings p join public.erp_incoming_documents d on d.id=p.document_id and d.company_id=p.company_id where p.company_id=c and p.expense_id<>new.id and lower(btrim(d.invoice_number))=lower(btrim(new.invoice_reference)) and (d.supplier_trn=new.supplier_trn or lower(btrim(d.supplier_name))=lower(btrim(new.supplier)))) then raise exception 'Electronic supplier invoice already posted' using errcode='22023';end if;
 return new;
end $$;
revoke all on function erp_private.incoming_expense_guard() from public,anon,authenticated,service_role;
create trigger aa_incoming_expense_guard before insert or update or delete on public.erp_expenses for each row execute function erp_private.incoming_expense_guard();
create function public.erp_post_incoming_expense(p_company integer,p_user uuid,p_document uuid,p_hash text,p_kind text,p_description text,p_allocations jsonb) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare d public.erp_incoming_documents%rowtype;r public.erp_incoming_reviews%rowtype;v public.erp_incoming_vat_reviews%rowtype;p public.erp_incoming_postings%rowtype;eid uuid; old_sub text; old_claims text;
begin
 if not public.erp_incoming_accounting_access(p_company,p_user) then raise exception 'Incoming accounting locked' using errcode='42501';end if;
 perform pg_advisory_xact_lock(16716,p_company);
 select * into d from public.erp_incoming_documents where company_id=p_company and id=p_document for update;
 if not found or d.evidence_sha256 is distinct from p_hash or coalesce(d.evidence->>'xml_sha256','') !~ '^[0-9a-f]{64}$' or d.evidence->>'xml_sha256' is distinct from encode(sha256(convert_to(d.evidence->>'xml_text','UTF8')),'hex') then raise exception 'Verified XML evidence required' using errcode='22023';end if;
 select * into p from public.erp_incoming_postings where document_id=d.id and company_id=p_company;
 if found then return jsonb_build_object('status','posted','id',d.id,'expense_id',p.expense_id,'financial_posted',true);end if;
 select * into r from public.erp_incoming_reviews where document_id=d.id and company_id=p_company and decision='approved_for_accounting_review' and evidence_sha256=p_hash;
 if not found then raise exception 'Review required' using errcode='22023';end if;
 select * into v from public.erp_incoming_vat_reviews where document_id=d.id and company_id=p_company and evidence_sha256=p_hash;
 if not found or v.reviewed_by=r.reviewed_by or not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=v.reviewed_by and m.active and m.role='admin') then raise exception 'Current independent VAT review required' using errcode='42501';end if;
 if exists(select 1 from public.erp_expenses e where e.company_id=p_company and lower(btrim(e.invoice_reference))=lower(btrim(d.invoice_number)) and (e.supplier_trn=d.supplier_trn or lower(btrim(e.supplier))=lower(btrim(d.supplier_name)))) then raise exception 'Existing expense requires reconciliation' using errcode='22023';end if;
 if p_kind not in ('admin','material') or p_description is null or length(btrim(p_description)) not between 3 and 800 or jsonb_typeof(p_allocations) is distinct from 'array' then raise exception 'Expense classification required' using errcode='22023';end if;
 -- Preserve the existing audited expense trigger's authenticated identity.
 -- This owner-only RPC is not executable by any application role.
 old_sub:=current_setting('request.jwt.claim.sub',true);old_claims:=current_setting('request.jwt.claims',true);
 perform set_config('request.jwt.claim.sub',p_user::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',p_user::text,'role','authenticated')::text,true);
 insert into public.erp_expenses(company_id,kind,expense_date,description,supplier,invoice_reference,supplier_trn,net_fils,vat_fils,recoverable_vat_fils,allocation_inputs,remarks,created_by)
 values(p_company,p_kind,d.issue_date,btrim(p_description),d.supplier_name,d.invoice_number,d.supplier_trn,d.net_fils,d.vat_fils,v.recoverable_fils,p_allocations,'Verified electronic supplier invoice',p_user) returning id into eid;
 perform set_config('request.jwt.claim.sub',coalesce(old_sub,''),true);
 perform set_config('request.jwt.claims',coalesce(old_claims,''),true);
 insert into public.erp_incoming_postings(document_id,company_id,expense_id,posted_by) values(d.id,p_company,eid,p_user);
 return jsonb_build_object('status','posted','id',d.id,'expense_id',eid,'financial_posted',true);
end $$;
revoke all on function public.erp_post_incoming_expense(integer,uuid,uuid,text,text,text,jsonb) from public,anon,authenticated,service_role;
-- Payment recording only, never initiates a transfer. Lock the source payable
-- for both payments and reversals; idempotent retries cannot overpay it.
create function public.erp_record_supplier_payment(p_company integer,p_user uuid,p_document uuid,p_request uuid,p_amount bigint,p_date date,p_reference text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare d public.erp_incoming_documents%rowtype;p public.erp_supplier_payment_entries%rowtype;paid bigint;
begin
 if not public.erp_incoming_accounting_access(p_company,p_user) then raise exception 'Supplier payments locked' using errcode='42501';end if;
 select x.* into d from public.erp_incoming_documents x join public.erp_incoming_postings y on y.document_id=x.id and y.company_id=x.company_id where x.company_id=p_company and x.id=p_document for update of x;
 if not found then raise exception 'Posted payable required' using errcode='22023';end if;
 select * into p from public.erp_supplier_payment_entries where company_id=p_company and request_id=p_request;
 if found then
  if (p.document_id,p.amount_fils,p.payment_date,p.reference,p.recorded_by) is distinct from (p_document,p_amount,p_date,btrim(p_reference),p_user) then raise exception 'Payment request identity reused' using errcode='22023';end if;
  return jsonb_build_object('status','recorded','id',p.id,'transfer_initiated',false);
 end if;
 select coalesce(sum(e.amount_fils),0) into paid from public.erp_supplier_payment_entries e where e.document_id=d.id and not exists(select 1 from public.erp_supplier_payment_reversals z where z.payment_id=e.id);
 if p_amount is null or p_amount<=0 or p_amount>d.total_fils-paid or p_date is null or p_date<d.issue_date or p_date>(clock_timestamp() at time zone 'Asia/Dubai')::date or p_request is null or coalesce(length(btrim(p_reference)),0) not between 3 and 150 then raise exception 'Payment exceeds payable or invalid evidence' using errcode='22023';end if;
 insert into public.erp_supplier_payment_entries(document_id,company_id,request_id,amount_fils,payment_date,reference,recorded_by) values(d.id,p_company,p_request,p_amount,p_date,btrim(p_reference),p_user) returning * into p;
 return jsonb_build_object('status','recorded','id',p.id,'transfer_initiated',false);
end $$;
revoke all on function public.erp_record_supplier_payment(integer,uuid,uuid,uuid,bigint,date,text) from public,anon,authenticated,service_role;
create function public.erp_reverse_supplier_payment(p_company integer,p_user uuid,p_payment uuid,p_reason text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare p public.erp_supplier_payment_entries%rowtype;
begin
 if not public.erp_incoming_accounting_access(p_company,p_user) then raise exception 'Supplier payments locked' using errcode='42501';end if;
 select * into p from public.erp_supplier_payment_entries where company_id=p_company and id=p_payment;
 if not found or coalesce(length(btrim(p_reason)),0) not between 8 and 800 then raise exception 'Payment or reason unavailable' using errcode='22023';end if;
 perform 1 from public.erp_incoming_documents where id=p.document_id and company_id=p_company for update;
 insert into public.erp_supplier_payment_reversals(payment_id,company_id,reason,reversed_by) values(p.id,p_company,btrim(p_reason),p_user) on conflict(payment_id) do nothing;
 return jsonb_build_object('status','reversed','id',p.id,'transfer_initiated',false);
end $$;
revoke all on function public.erp_reverse_supplier_payment(integer,uuid,uuid,text) from public,anon,authenticated,service_role;
-- Read-only, safe scoped summary; raw tax review and provider evidence private.
grant select(document_id,company_id,recoverable_fils) on public.erp_incoming_vat_reviews to service_role;
grant select(document_id,company_id,expense_id) on public.erp_incoming_postings to service_role;
grant select(id,document_id,company_id,amount_fils,payment_date,reference) on public.erp_supplier_payment_entries to service_role;
grant select(payment_id,company_id) on public.erp_supplier_payment_reversals to service_role;
create function public.erp_list_supplier_payables(p_company integer,p_user uuid) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare rows jsonb;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.issue_date desc,x.id desc),'[]'::jsonb) into rows from (
 select d.id,d.company_id,d.supplier_name,d.supplier_trn,d.invoice_number,d.issue_date,d.due_date,d.net_fils,d.vat_fils,d.total_fils,v.recoverable_fils,p.expense_id,coalesce(pay.paid,0)::bigint as paid_fils,(d.total_fils-coalesce(pay.paid,0))::bigint as outstanding_fils,coalesce(pay.entries,'[]'::jsonb) as payments
 from public.erp_incoming_documents d join public.erp_incoming_postings p on p.document_id=d.id and p.company_id=d.company_id join public.erp_incoming_vat_reviews v on v.document_id=d.id and v.company_id=d.company_id
 left join lateral(select sum(e.amount_fils) filter(where z.payment_id is null) as paid,jsonb_agg(jsonb_build_object('id',e.id,'amount_fils',e.amount_fils,'date',e.payment_date,'reference',e.reference,'reversed',z.payment_id is not null) order by e.payment_date desc,e.id) as entries from public.erp_supplier_payment_entries e left join public.erp_supplier_payment_reversals z on z.payment_id=e.id and z.company_id=e.company_id where e.document_id=d.id and e.company_id=d.company_id) pay on true
 where d.company_id=p_company order by d.issue_date desc,d.id desc limit 51) x;
 return jsonb_build_object('company_id',p_company,'environment','live','payment_enabled',false,'truncated',jsonb_array_length(rows)>50,'rows',(select coalesce(jsonb_agg(value order by ordinality),'[]'::jsonb) from jsonb_array_elements(rows) with ordinality where ordinality<=50));
end $$;
revoke all on function public.erp_list_supplier_payables(integer,uuid) from public,anon,authenticated,service_role;
grant execute on function public.erp_list_supplier_payables(integer,uuid) to service_role;
commit;