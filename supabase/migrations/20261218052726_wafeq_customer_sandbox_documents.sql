-- Isolated provider sandbox evidence. No trigger, FK cascade or write into ERP accounting.
begin;
-- Record scopes requested by a pending OAuth attempt without treating them as granted.
alter table public.erp_wafeq_sandbox_connections
  add column requested_scopes text[] not null default array['invoices:read']::text[],
  add constraint wafeq_sandbox_requested_scopes_check check (
    requested_scopes = array['invoices:read']::text[] or
    requested_scopes = array['invoices:read','invoices:write']::text[]
  );
create table public.erp_wafeq_sandbox_documents (
  id uuid primary key,
  company_id integer not null check (company_id > 0),
  connection_attempt_id uuid not null,
  taxpayer_id text not null check (taxpayer_id ~ '^txpay_[A-Za-z0-9_-]+$'),
  grant_id text not null check (grant_id ~ '^tgr_[A-Za-z0-9_-]+$'),
  source_invoice_id uuid not null,
  source_version integer not null check (source_version >= 0),
  source_invoice_number text not null check (length(source_invoice_number) between 1 and 250),
  invoice_number text not null unique check (invoice_number ~ '^SBX-[a-f0-9-]{36}$'),
  idempotency_key text not null unique check (idempotency_key = invoice_number),
  payload text not null check (length(payload) between 1 and 65536),
  net_fils bigint not null check (net_fils > 0),
  vat_fils bigint not null check (vat_fils >= 0),
  total_fils bigint not null check (total_fils = net_fils + vat_fils),
  status text not null default 'draft' check (status in ('draft','invalid','validated','submitting','uncertain','accepted')),
  validation_errors jsonb not null default '[]'::jsonb check (jsonb_typeof(validation_errors)='array'),
  validation_warnings jsonb not null default '[]'::jsonb check (jsonb_typeof(validation_warnings)='array'),
  validated_at timestamptz,
  document_id text unique check (document_id ~ '^inv_[A-Za-z0-9_-]+$'),
  submission_status text check (submission_status in ('queued','reporting_only','delivered','failed')),
  delivery_status text,
  provider_document_status text,
  amount_status text not null default 'pending' check (amount_status in ('pending','total_matched','mismatch','unavailable')),
  observed_total_fils bigint check (observed_total_fils >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  revision integer not null default 0 check (revision >= 0),
  unique(company_id,connection_attempt_id,grant_id,source_invoice_id,source_version),
  check ((status='accepted') = (document_id is not null)),
  check (status not in ('validated','submitting','uncertain','accepted') or validated_at is not null)
);
alter table public.erp_wafeq_sandbox_documents enable row level security;
revoke all on public.erp_wafeq_sandbox_documents from public, anon, authenticated, service_role;
grant select, insert, update on public.erp_wafeq_sandbox_documents to service_role;
create index erp_wafeq_sandbox_documents_company_created on public.erp_wafeq_sandbox_documents(company_id, created_at desc, id desc);
comment on table public.erp_wafeq_sandbox_documents is 'Wafeq test-mode copies only; service role guarded by current company admin session. Not fiscal documents.';
commit;
