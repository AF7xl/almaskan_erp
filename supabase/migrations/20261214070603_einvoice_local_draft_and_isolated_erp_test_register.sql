begin;
-- Real ERP drafts are immutable local evidence, never a submission queue.
create table public.erp_einvoice_local_drafts(
 id uuid primary key default gen_random_uuid(),
 company_id integer not null,
 invoice_id uuid not null,
 source_version integer not null check(source_version>0),
 content_sha256 text not null check(content_sha256 ~ '^[a-f0-9]{64}$'),
 evidence jsonb not null check(jsonb_typeof(evidence)='object' and octet_length(evidence::text)<=131072),
 prepared_by uuid not null,
 prepared_at timestamptz not null default now(),
 foreign key(company_id,invoice_id) references public.erp_invoices(company_id,id),
 unique(company_id,invoice_id,content_sha256),
 check(evidence->>'send_enabled'='false'),
 check(evidence->>'draft_status'='draft_prepared')
);
alter table public.erp_einvoice_local_drafts enable row level security;
revoke all on public.erp_einvoice_local_drafts from public,anon,authenticated,service_role;
grant select,insert on public.erp_einvoice_local_drafts to service_role;
-- Separate single synthetic document; no foreign key to actual invoices.
create table public.erp_wafeq_erp_test(
 company_id integer primary key references public.erp_company(id),
 connection_attempt_id uuid not null references public.erp_wafeq_sandbox_connections(attempt_id),
 taxpayer_id text not null,
 grant_id text not null,
 source_id uuid not null unique,
 invoice_number text not null unique check(invoice_number like 'ERP-GUIDE-%' and length(invoice_number)<=64),
 idempotency_key text not null unique check(idempotency_key=invoice_number),
 payload text not null check(length(payload) between 1 and 16000),
 net_fils bigint not null check(net_fils=123457),
 vat_fils bigint not null check(vat_fils=6173),
 total_fils bigint not null check(total_fils=129630 and total_fils=net_fils+vat_fils),
 status text not null default 'validated' check(status in ('validated','submitting','accepted','needs_review')),
 document_id text unique,
 submission_status text check(submission_status in ('queued','reporting_only','delivered','failed')),
 http_status integer check(http_status between 100 and 599),
 delivery_status text,
 provider_document_status text,
 sandbox_tax_response text check(sandbox_tax_response in ('reported','not_reported')),
 observed_total_fils bigint check(observed_total_fils>=0),
 amount_status text not null default 'pending' check(amount_status in ('pending','total_matched','mismatch','unavailable')),
 validated_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check((status='accepted')=(document_id is not null)),
 check((status='accepted')=(submission_status is not null)),
 check(status='accepted' or (observed_total_fils is null and amount_status='pending')),
 check(amount_status<>'total_matched' or (observed_total_fils is not null and observed_total_fils=total_fils)),
 check(amount_status<>'mismatch' or (observed_total_fils is not null and observed_total_fils<>total_fils))
);
alter table public.erp_wafeq_erp_test enable row level security;
revoke all on public.erp_wafeq_erp_test from public,anon,authenticated,service_role;
grant select,insert on public.erp_wafeq_erp_test to service_role;
grant update(status,document_id,submission_status,http_status,delivery_status,provider_document_status,sandbox_tax_response,observed_total_fils,amount_status,updated_at) on public.erp_wafeq_erp_test to service_role;
commit;
