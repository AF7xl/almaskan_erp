begin;
create function public.erp_incoming_release_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $$select false$$;
revoke all on function public.erp_incoming_release_enabled() from public,anon,authenticated,service_role;
-- Separate paid inbound consent; never overwrite the outgoing authorization.
create table public.erp_incoming_grants(
 company_id integer primary key references public.erp_company(id),
 attempt_id uuid not null unique,
 taxpayer_id text not null check(taxpayer_id ~ '^txpay_[A-Za-z0-9_-]{1,100}$'),
 grant_id text not null unique check(grant_id ~ '^tgr_[A-Za-z0-9_-]{1,100}$'),
 tin text not null check(tin ~ '^1[0-9]{9}$'),
 scopes text[] not null check(scopes=array['inbound:read','invoices:read','taxpayer:read']),
 approved_by uuid not null,
 authorized_at timestamptz not null default clock_timestamp(),
 revoked_at timestamptz,
 check(revoked_at is null or revoked_at>=authorized_at)
);
create table public.erp_incoming_documents(
 id uuid primary key default gen_random_uuid(),
 company_id integer not null references public.erp_company(id),
 provider_document_id text not null check(provider_document_id ~ '^inv_[A-Za-z0-9_-]{1,100}$'),
 connection_attempt_id uuid not null references public.erp_incoming_grants(attempt_id),
 taxpayer_id text not null,
 grant_id text not null,
 buyer_trn text not null check(buyer_trn ~ '^1[0-9]{12}03$'),
 supplier_trn text not null check(supplier_trn ~ '^1[0-9]{12}03$' and supplier_trn<>buyer_trn),
 supplier_name text not null check(length(btrim(supplier_name)) between 1 and 250),
 invoice_number text not null check(length(btrim(invoice_number)) between 1 and 100),
 issue_date date not null,
 due_date date,
 net_fils bigint not null check(net_fils between 1 and 1000000000000),
 vat_fils bigint not null check(vat_fils=round(net_fils::numeric*0.05)),
 total_fils bigint generated always as(net_fils+vat_fils) stored,
 evidence jsonb not null check(jsonb_typeof(evidence)='object' and octet_length(evidence::text)<=262144),
 evidence_sha256 text not null check(evidence_sha256=encode(sha256(convert_to(evidence::text,'UTF8')),'hex')),
 received_at timestamptz not null default clock_timestamp(),
 unique(company_id,provider_document_id),
 check(due_date is null or due_date>=issue_date)
);
create unique index incoming_supplier_invoice_unique on public.erp_incoming_documents(company_id,supplier_trn,lower(btrim(invoice_number)));
create table public.erp_incoming_reviews(
 document_id uuid primary key references public.erp_incoming_documents(id),
 company_id integer not null references public.erp_company(id),
 reviewed_by uuid not null,
 evidence_sha256 text not null check(evidence_sha256 ~ '^[0-9a-f]{64}$'),
 decision text not null check(decision in ('approved_for_accounting_review','excluded')),
 reason text not null check(length(btrim(reason)) between 8 and 800),
 project_id uuid references public.erp_projects(id),
 reviewed_at timestamptz not null default clock_timestamp(),
 check(decision<>'excluded' or project_id is null)
);
alter table public.erp_incoming_grants enable row level security;
alter table public.erp_incoming_documents enable row level security;
alter table public.erp_incoming_reviews enable row level security;
revoke all on public.erp_incoming_grants,public.erp_incoming_documents,public.erp_incoming_reviews from public,anon,authenticated,service_role;
create trigger incoming_document_immutable before update or delete on public.erp_incoming_documents for each row execute function public.erp_live_evidence_immutable();
create trigger incoming_review_immutable before update or delete on public.erp_incoming_reviews for each row execute function public.erp_live_evidence_immutable();
create index incoming_company_received on public.erp_incoming_documents(company_id,received_at desc,id);
-- Only server-normalized evidence, not a caller-supplied provider response.
create function public.erp_incoming_ingest(p_company integer,p_user uuid,p_attempt uuid,p_evidence jsonb)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare g public.erp_incoming_grants%rowtype; c public.erp_company%rowtype; d public.erp_incoming_documents%rowtype; n bigint; v bigint; t bigint; num text; supplier text; buyer text; provider text; dt date; due date;
begin
 if not public.erp_incoming_release_enabled() then raise exception 'Incoming release locked' using errcode='42501';end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 select * into g from public.erp_incoming_grants where company_id=p_company and attempt_id=p_attempt and revoked_at is null for update;
 if not found then raise exception 'Incoming authorization required' using errcode='42501';end if;
 select * into strict c from public.erp_company where id=p_company;
 buyer:=p_evidence->>'buyer_trn';supplier:=p_evidence->>'supplier_trn';provider:=p_evidence->>'provider_document_id';num:=btrim(p_evidence->>'invoice_number');
 if p_evidence is null or jsonb_typeof(p_evidence)<>'object' or octet_length(p_evidence::text)>262144
 or p_evidence->>'direction' is distinct from 'inbound' or p_evidence->>'currency' is distinct from 'AED' or p_evidence->>'invoice_type_code' is distinct from '380'
 or buyer is distinct from c.trn or left(buyer,10) is distinct from g.tin or coalesce(buyer,'') !~ '^1[0-9]{12}03$' or coalesce(supplier,'') !~ '^1[0-9]{12}03$' or supplier=buyer
 or coalesce(provider,'') !~ '^inv_[A-Za-z0-9_-]{1,100}$' or coalesce(length(num),0) not between 1 and 100
 or coalesce(length(btrim(p_evidence->>'supplier_name')),0) not between 1 and 250
 or coalesce(p_evidence->>'net_fils','') !~ '^[0-9]{1,13}$' or coalesce(p_evidence->>'vat_fils','') !~ '^[0-9]{1,13}$' or coalesce(p_evidence->>'total_fils','') !~ '^[0-9]{1,13}$'
 or coalesce(p_evidence->>'issue_date','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Unsupported incoming evidence' using errcode='22023';end if;
 n:=(p_evidence->>'net_fils')::bigint;v:=(p_evidence->>'vat_fils')::bigint;t:=(p_evidence->>'total_fils')::bigint;dt:=(p_evidence->>'issue_date')::date;due:=nullif(p_evidence->>'due_date','')::date;
 if n not between 1 and 1000000000000 or v<>round(n::numeric*0.05) or t<>n+v or dt>(clock_timestamp() at time zone 'Asia/Dubai')::date or due<dt then raise exception 'Incoming amount or date mismatch' using errcode='22023';end if;
 select * into d from public.erp_incoming_documents where company_id=p_company and provider_document_id=provider;
 if found then
  if d.evidence is distinct from p_evidence then return jsonb_build_object('status','conflict','reason','provider_evidence_changed');end if;
  return jsonb_build_object('status','already_received','id',d.id,'financial_posted',false);
 end if;
 if exists(select 1 from public.erp_incoming_documents x where x.company_id=p_company and x.supplier_trn=supplier and lower(btrim(x.invoice_number))=lower(num)) then return jsonb_build_object('status','conflict','reason','supplier_invoice_duplicate');end if;
 insert into public.erp_incoming_documents(company_id,provider_document_id,connection_attempt_id,taxpayer_id,grant_id,buyer_trn,supplier_trn,supplier_name,invoice_number,issue_date,due_date,net_fils,vat_fils,evidence,evidence_sha256)
 values(p_company,provider,p_attempt,g.taxpayer_id,g.grant_id,buyer,supplier,btrim(p_evidence->>'supplier_name'),num,dt,due,n,v,p_evidence,encode(sha256(convert_to(p_evidence::text,'UTF8')),'hex')) returning * into d;
 return jsonb_build_object('status','received_for_review','id',d.id,'financial_posted',false);
end $$;
revoke all on function public.erp_incoming_ingest(integer,uuid,uuid,jsonb) from public,anon,authenticated,service_role;
create function public.erp_incoming_review(p_company integer,p_user uuid,p_document uuid,p_hash text,p_decision text,p_reason text,p_project uuid default null)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare d public.erp_incoming_documents%rowtype;r public.erp_incoming_reviews%rowtype;
begin
 if not public.erp_incoming_release_enabled() then raise exception 'Incoming release locked' using errcode='42501';end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 select * into d from public.erp_incoming_documents where company_id=p_company and id=p_document for update;
 if not found or d.evidence_sha256 is distinct from p_hash then raise exception 'Incoming evidence mismatch' using errcode='22023';end if;
 if p_project is not null and not exists(select 1 from public.erp_projects p where p.id=p_project and p.company_id=p_company) then raise exception 'Project unavailable' using errcode='22023';end if;
 select * into r from public.erp_incoming_reviews where document_id=d.id;
 if found then
  if (r.reviewed_by,r.decision,r.reason,r.project_id) is distinct from (p_user,p_decision,btrim(p_reason),p_project) then raise exception 'Review immutable' using errcode='22023';end if;
 else
  insert into public.erp_incoming_reviews(document_id,company_id,reviewed_by,evidence_sha256,decision,reason,project_id) values(d.id,p_company,p_user,p_hash,p_decision,btrim(p_reason),p_project) returning * into r;
 end if;
 return jsonb_build_object('status',r.decision,'id',d.id,'financial_posted',false);
end $$;
revoke all on function public.erp_incoming_review(integer,uuid,uuid,text,text,text,uuid) from public,anon,authenticated,service_role;
grant select(id,company_id,supplier_name,supplier_trn,invoice_number,issue_date,due_date,net_fils,vat_fils,total_fils,evidence_sha256,received_at) on public.erp_incoming_documents to service_role;
grant select(document_id,company_id,decision,reviewed_at,project_id) on public.erp_incoming_reviews to service_role;
create function public.erp_list_incoming_workspace(p_company integer,p_user uuid) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare rows jsonb;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.received_at desc,x.id desc),'[]'::jsonb) into rows from (
 select d.id,d.company_id,d.supplier_name,d.supplier_trn,d.invoice_number,d.issue_date,d.due_date,d.net_fils,d.vat_fils,d.total_fils,d.evidence_sha256,d.received_at,coalesce(r.decision,'pending_review') as status,r.reviewed_at,r.project_id,
 exists(select 1 from public.erp_expenses e where e.company_id=d.company_id and lower(btrim(e.invoice_reference))=lower(btrim(d.invoice_number)) and (e.supplier_trn=d.supplier_trn or lower(btrim(e.supplier))=lower(btrim(d.supplier_name)))) as possible_existing_expense
 from public.erp_incoming_documents d left join public.erp_incoming_reviews r on r.document_id=d.id and r.company_id=d.company_id where d.company_id=p_company order by d.received_at desc,d.id desc limit 51) x;
 return jsonb_build_object('company_id',p_company,'environment','live','send_enabled',false,'financial_posted',false,'sync_enabled',false,'review_enabled',false,'truncated',jsonb_array_length(rows)>50,'rows',(select coalesce(jsonb_agg(value order by ordinality),'[]'::jsonb) from jsonb_array_elements(rows) with ordinality where ordinality<=50));
end $$;
revoke all on function public.erp_list_incoming_workspace(integer,uuid) from public,anon,authenticated,service_role;
grant execute on function public.erp_list_incoming_workspace(integer,uuid) to service_role;
commit;