begin;
-- Owner-only transactional primitives. No runtime execute or write grants.
-- Provider validation evidence is distinct from user approval.
create table public.erp_einvoice_live_validations(
 id uuid primary key default gen_random_uuid(),
 company_id integer not null references public.erp_company(id),
 draft_id uuid not null references public.erp_einvoice_local_drafts(id),
 connection_attempt_id uuid not null,
 grant_id text not null,
 taxpayer_id text not null,
 payload text not null check(octet_length(payload) between 2 and 262144),
 payload_sha256 text not null check(payload_sha256=encode(sha256(convert_to(payload,'UTF8')),'hex')),
 response jsonb not null check(jsonb_typeof(response)='object' and octet_length(response::text)<=65536),
 validated_at timestamptz not null default clock_timestamp(),
 unique(id,company_id),
 check(response->'valid' is not distinct from 'true'::jsonb and response->>'invoice_type_code' is not distinct from '380' and response->>'route' is not distinct from 'delivery' and response->'errors' is not distinct from '[]'::jsonb and response->'warnings' is not distinct from '[]'::jsonb)
);
create table public.erp_einvoice_live_approvals(
 validation_id uuid primary key references public.erp_einvoice_live_validations(id),
 approved_by uuid not null,
 approved_at timestamptz not null default clock_timestamp()
);
alter table public.erp_einvoice_live_validations enable row level security;
alter table public.erp_einvoice_live_approvals enable row level security;
revoke all on public.erp_einvoice_live_validations,public.erp_einvoice_live_approvals from public,anon,authenticated,service_role;
create function public.erp_live_evidence_immutable()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $$
begin
 raise exception 'Live validation and approval evidence is immutable' using errcode='22023';
end $$;
revoke all on function public.erp_live_evidence_immutable() from public,anon,authenticated,service_role;
create trigger live_validation_immutable before update or delete on public.erp_einvoice_live_validations for each row execute function public.erp_live_evidence_immutable();
create trigger live_approval_immutable before update or delete on public.erp_einvoice_live_approvals for each row execute function public.erp_live_evidence_immutable();
alter table public.erp_einvoice_live_submissions add column validation_id uuid unique references public.erp_einvoice_live_validations(id);
-- Current deployment has zero reservations. Future writes require this binding.
alter table public.erp_einvoice_live_submissions alter column validation_id set not null;
-- Deployment lock: no configuration switch that a client or service role can enable.
create function public.erp_live_submission_release_enabled()
returns boolean language sql stable security invoker set search_path=pg_catalog as $$select false$$;
revoke all on function public.erp_live_submission_release_enabled() from public,anon,authenticated,service_role;
-- A production release must replace the lock only after actual write grants,
-- tax/legal scope, external history and provider validation are independently verified.
create function public.erp_live_reserve_validated_invoice(p_company integer,p_validation uuid,p_user uuid)
returns uuid language plpgsql security invoker set search_path=pg_catalog as $$
declare
 v public.erp_einvoice_live_validations%rowtype;
 d public.erp_einvoice_local_drafts%rowtype;
 i public.erp_invoices%rowtype;
 r public.erp_einvoice_live_submissions%rowtype;
 approval public.erp_einvoice_live_approvals%rowtype;
begin
 if not public.erp_live_submission_release_enabled() then raise exception 'Production release locked' using errcode='42501'; end if;
 select * into v from public.erp_einvoice_live_validations where id=p_validation and company_id=p_company;
 if not found then raise exception 'Validation unavailable' using errcode='22023'; end if;
 select * into d from public.erp_einvoice_local_drafts where id=v.draft_id and company_id=p_company;
 if not found then raise exception 'Draft unavailable' using errcode='22023'; end if;
 select * into i from public.erp_invoices where id=d.invoice_id and company_id=p_company for update;
 if not found or i.version is distinct from d.source_version or i.status<>'issued' or i.kind<>'tax_invoice' then raise exception 'Source changed' using errcode='22023'; end if;
 select * into approval from public.erp_einvoice_live_approvals where validation_id=v.id;
 if not found or approval.approved_by is distinct from p_user or approval.approved_at<v.validated_at or approval.approved_at>clock_timestamp() or v.validated_at<clock_timestamp()-interval '10 minutes' then raise exception 'Fresh explicit approval required' using errcode='22023'; end if;
 -- Strict first-release scope: exact archived payload only, no reporting-only,
 -- warning-bearing, altered, or unverified-recipient validation response.
 if v.payload::jsonb is distinct from d.evidence->'draft' or v.payload::jsonb->>'source_id' is distinct from i.id::text or v.payload::jsonb->>'invoice_number' is distinct from i.invoice_number or v.payload::jsonb->>'currency' is distinct from 'AED' or v.response->>'invoice_id' is distinct from i.invoice_number or v.response->>'effective_recipient_id' is distinct from v.payload::jsonb#>>'{customer,id}' or coalesce(v.response->>'effective_recipient_id','') !~ '^0235:1[0-9]{9}$' then raise exception 'Validation does not match draft' using errcode='22023'; end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501'; end if;
 select * into r from public.erp_einvoice_live_submissions where company_id=p_company and invoice_id=i.id;
 if found then
   if r.validation_id=v.id and r.approved_by=p_user and r.payload_sha256=v.payload_sha256 and r.status='reserved' then return r.id; end if;
   raise exception 'Original invoice already reserved' using errcode='22023';
 end if;
 insert into public.erp_einvoice_live_submissions(company_id,invoice_id,draft_id,source_version,evidence_sha256,payload,payload_sha256,idempotency_key,connection_attempt_id,taxpayer_id,grant_id,approved_by,approved_at,validated_at,validation_id)
 values(p_company,i.id,d.id,d.source_version,d.content_sha256,v.payload,v.payload_sha256,'erp-live-'||i.id::text||'-'||v.payload_sha256,v.connection_attempt_id,v.taxpayer_id,v.grant_id,p_user,approval.approved_at,v.validated_at,v.id) returning id into r.id;
 return r.id;
end $$;
revoke all on function public.erp_live_reserve_validated_invoice(integer,uuid,uuid) from public,anon,authenticated,service_role;
create function public.erp_live_claim_submission(p_company integer,p_id uuid,p_user uuid)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare r public.erp_einvoice_live_submissions%rowtype;
begin
 if not public.erp_live_submission_release_enabled() then raise exception 'Production release locked' using errcode='42501'; end if;
 select * into r from public.erp_einvoice_live_submissions where id=p_id and company_id=p_company for update;
 if not found or r.status<>'reserved' or r.approved_by is distinct from p_user then return null; end if;
 perform 1 from public.erp_invoices where id=r.invoice_id and company_id=p_company and version=r.source_version and kind='tax_invoice' and status='issued' for update;
 if not found or r.validated_at<clock_timestamp()-interval '10 minutes' or exists(select 1 from public.erp_invoice_credits c where c.company_id=p_company and c.invoice_id=r.invoice_id) or exists(select 1 from public.erp_record_removals x where x.company_id=p_company and x.entity='erp_invoices' and x.record_id=r.invoice_id) then raise exception 'Source or validation changed' using errcode='22023'; end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') or not exists(select 1 from public.erp_wafeq_live_connections l where l.company_id=p_company and l.status='authorized' and l.attempt_id=r.connection_attempt_id and l.taxpayer_id=r.taxpayer_id and l.grant_id=r.grant_id) then raise exception 'Authorization changed' using errcode='42501'; end if;
 update public.erp_einvoice_live_submissions set status='submitting',updated_at=clock_timestamp() where id=r.id and status='reserved' returning * into r;
 if not found then return null; end if;
 return to_jsonb(r);
end $$;
revoke all on function public.erp_live_claim_submission(integer,uuid,uuid) from public,anon,authenticated,service_role;
create function public.erp_live_finish_submission(p_company integer,p_id uuid,p_expected text,p_next text,p_document text default null,p_submission text default null)
returns boolean language plpgsql security invoker set search_path=pg_catalog as $$
begin
 if not public.erp_live_submission_release_enabled() then raise exception 'Production release locked' using errcode='42501'; end if;
 if not (p_expected='submitting' and p_next in ('accepted','uncertain') or p_expected='uncertain' and p_next='accepted') then raise exception 'Invalid outcome transition' using errcode='22023'; end if;
 update public.erp_einvoice_live_submissions set status=p_next,document_id=p_document,submission_status=p_submission,updated_at=clock_timestamp() where company_id=p_company and id=p_id and status=p_expected;
 return found;
end $$;
revoke all on function public.erp_live_finish_submission(integer,uuid,text,text,text,text) from public,anon,authenticated,service_role;
commit;