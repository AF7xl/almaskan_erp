begin;
create table public.erp_wafeq_sandbox_samples (
 company_id integer primary key references public.erp_company(id) on delete restrict,
 connection_attempt_id uuid not null references public.erp_wafeq_sandbox_connections(attempt_id) on delete restrict,
 taxpayer_id text not null check(taxpayer_id ~ '^txpay_[A-Za-z0-9_-]+$'),
 grant_id text not null check(grant_id ~ '^tgr_[A-Za-z0-9_-]+$'),
 invoice_number text not null unique check(invoice_number ~ '^ERP-TEST-[0-9a-f-]{36}$'),
 idempotency_key text not null unique check(idempotency_key = invoice_number),
 payload text not null check(length(payload) between 1 and 8192),
 status text not null check(status in ('validated','submitting','accepted','needs_review')),
 validated_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 document_id text unique check(document_id is null or document_id ~ '^inv_[A-Za-z0-9_-]{1,100}$'),
 submission_status text check(submission_status is null or submission_status in ('queued','delivered','failed','reporting_only')),
 delivery_status text check(delivery_status is null or delivery_status in ('queued','sending','retrying','sent','received_by_ap','forwarded','delivered_confirmed','rejected','failed','attention_required','not_applicable')),
 tdd_status text check(tdd_status is null or tdd_status='not_reported'),
 http_status integer check(http_status is null or http_status between 100 and 599),
 check((status='accepted' and document_id is not null and submission_status is not null) or (status<>'accepted' and document_id is null and submission_status is null))
);
alter table public.erp_wafeq_sandbox_samples enable row level security;
revoke all on public.erp_wafeq_sandbox_samples from public,anon,authenticated;
grant select,insert,update on public.erp_wafeq_sandbox_samples to service_role;
commit;