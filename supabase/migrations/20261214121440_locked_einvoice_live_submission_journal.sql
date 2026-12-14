begin;
-- Live journal is intentionally not writable by runtime roles in this release.
-- One original transmission per source invoice; corrections use a separate future workflow.
create table public.erp_einvoice_live_submissions (
 id uuid primary key default gen_random_uuid(),
 company_id integer not null references public.erp_company(id),
 invoice_id uuid not null references public.erp_invoices(id),
 draft_id uuid not null unique references public.erp_einvoice_local_drafts(id),
 source_version integer not null check(source_version>0),
 evidence_sha256 text not null check(evidence_sha256 ~ '^[a-f0-9]{64}$'),
 payload text not null check(octet_length(payload) between 2 and 262144),
 payload_sha256 text not null check(payload_sha256=encode(sha256(convert_to(payload,'UTF8')),'hex')),
 idempotency_key text not null unique check(idempotency_key='erp-live-'||invoice_id::text||'-'||payload_sha256),
 connection_attempt_id uuid not null,
 taxpayer_id text not null check(taxpayer_id ~ '^txpay_[A-Za-z0-9_-]{1,100}$'),
 grant_id text not null check(grant_id ~ '^tgr_[A-Za-z0-9_-]{1,100}$'),
 approved_by uuid not null,
 approved_at timestamptz not null,
 validated_at timestamptz not null,
 reserved_at timestamptz not null default now(),
 status text not null default 'reserved' check(status in ('reserved','submitting','uncertain','accepted')),
 document_id text unique check(document_id ~ '^inv_[A-Za-z0-9_-]{1,100}$'),
 submission_status text check(submission_status in ('queued','reporting_only','delivered','failed')),
 updated_at timestamptz not null default now(),
 unique(company_id,invoice_id),
 check(validated_at<=approved_at and approved_at<=reserved_at),
 check((status='accepted')=(document_id is not null and submission_status is not null)),
 check(status='accepted' or (document_id is null and submission_status is null))
);
alter table public.erp_einvoice_live_submissions enable row level security;
revoke all on public.erp_einvoice_live_submissions from public,anon,authenticated,service_role;
-- Only safe status metadata may be selected by the runtime; no payload exposure.
grant select(id,company_id,invoice_id,draft_id,status,document_id,submission_status,updated_at) on public.erp_einvoice_live_submissions to service_role;
-- Even a future writer must use the one-way state machine. No edits to identity,
-- approved bytes, grant, timestamps or original key after reservation.
create function public.erp_guard_einvoice_live_submission()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $fn$
begin
 if tg_op='DELETE' then raise exception 'Live reservation cannot be deleted' using errcode='22023'; end if;
 if tg_op='INSERT' then
   if new.status<>'reserved' then raise exception 'Initial reservation required' using errcode='22023'; end if;
   if not exists(select 1 from public.erp_einvoice_local_drafts d join public.erp_einvoice_local_reviews r on r.draft_id=d.id join public.erp_invoices i on i.id=d.invoice_id and i.company_id=d.company_id
       where d.id=new.draft_id and d.company_id=new.company_id and d.invoice_id=new.invoice_id and d.source_version=new.source_version and d.content_sha256=new.evidence_sha256
       and r.evidence_sha256=d.content_sha256 and not r.send_enabled and i.version=d.source_version and i.kind='tax_invoice' and i.status='issued'
       and not exists(select 1 from public.erp_invoice_credits c where c.company_id=i.company_id and c.invoice_id=i.id)
       and not exists(select 1 from public.erp_record_removals x where x.company_id=i.company_id and x.entity='erp_invoices' and x.record_id=i.id)) then
     raise exception 'Current reviewed draft required' using errcode='22023';
   end if;
   if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=new.approved_by and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501'; end if;
   if not exists(select 1 from public.erp_wafeq_live_connections l where l.company_id=new.company_id and l.status='authorized' and l.attempt_id=new.connection_attempt_id and l.taxpayer_id=new.taxpayer_id and l.grant_id=new.grant_id) then raise exception 'Live grant mismatch' using errcode='22023'; end if;
   return new;
 end if;
 if (to_jsonb(new)-array['status','document_id','submission_status','updated_at']) is distinct from (to_jsonb(old)-array['status','document_id','submission_status','updated_at']) then raise exception 'Reserved identity is immutable' using errcode='22023'; end if;
 if not ((old.status='reserved' and new.status='submitting') or (old.status='submitting' and new.status in ('uncertain','accepted')) or (old.status='uncertain' and new.status='accepted')) then raise exception 'Invalid live submission transition' using errcode='22023'; end if;
 if new.updated_at<old.updated_at then raise exception 'Invalid observation time' using errcode='22023'; end if;
 return new;
end
$fn$;
revoke all on function public.erp_guard_einvoice_live_submission() from public,anon,authenticated,service_role;
create trigger erp_live_submission_guard before insert or update or delete on public.erp_einvoice_live_submissions for each row execute function public.erp_guard_einvoice_live_submission();
comment on table public.erp_einvoice_live_submissions is 'Locked release scaffold: no runtime writes. Future write grant, validated payload binding and atomic claim RPC must be independently reviewed before activation.';
commit;