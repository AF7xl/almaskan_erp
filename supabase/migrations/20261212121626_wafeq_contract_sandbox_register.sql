begin;
create table public.erp_wafeq_contract_samples(
 company_id integer not null references public.erp_company(id),
 connection_attempt_id uuid not null references public.erp_wafeq_sandbox_connections(attempt_id),
 taxpayer_id text not null,
 grant_id text not null,
 batch_id uuid not null,
 stage text not null check(stage in ('advance','progress','final')),
 invoice_number text not null unique check(length(invoice_number)<=64 and invoice_number like 'ERP-MAP-%'),
 idempotency_key text not null unique,
 payload text not null check(length(payload) between 1 and 16000),
 net_fils bigint not null,
 vat_fils bigint not null,
 total_fils bigint not null,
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
 primary key(company_id,stage),
 check((stage='progress' and net_fils=400000 and vat_fils=20000) or (stage in ('advance','final') and net_fils=300000 and vat_fils=15000)),
 check(total_fils=net_fils+vat_fils),
 check((status='accepted')=(document_id is not null)),
 check((status='accepted')=(submission_status is not null)),
 check(status='accepted' or (observed_total_fils is null and amount_status='pending')),
 check(amount_status<>'total_matched' or (observed_total_fils is not null and observed_total_fils=total_fils)),
 check(amount_status<>'mismatch' or (observed_total_fils is not null and observed_total_fils<>total_fils))
);
alter table public.erp_wafeq_contract_samples enable row level security;
revoke all on public.erp_wafeq_contract_samples from public,anon,authenticated,service_role;
grant select,insert on public.erp_wafeq_contract_samples to service_role;
grant update(status,document_id,submission_status,http_status,delivery_status,provider_document_status,sandbox_tax_response,observed_total_fils,amount_status,updated_at) on public.erp_wafeq_contract_samples to service_role;
commit;