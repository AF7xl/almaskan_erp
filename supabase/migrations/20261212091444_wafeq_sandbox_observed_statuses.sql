begin;
-- Keep the original HTTP acceptance status and the real-tax-status guard.
-- These new columns represent only provider sandbox observations.
alter table public.erp_wafeq_sandbox_samples
 add column sandbox_tax_response text check(sandbox_tax_response in ('reported','not_reported')),
 add column provider_document_status text check(provider_document_status in ('queued','delivered','failed','reporting_only')),
 add constraint wafeq_sample_sandbox_observation_guard check(
 (sandbox_tax_response is null or status='accepted')
 and (provider_document_status is null or status='accepted')
 and (sandbox_tax_response is distinct from 'reported' or tdd_status is null)
 );
commit;