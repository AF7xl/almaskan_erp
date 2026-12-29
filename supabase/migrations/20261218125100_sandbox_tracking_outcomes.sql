-- Sandbox evidence only. Existing observations remain valid until rechecked.
begin;
alter table public.erp_wafeq_sandbox_documents
  drop constraint erp_wafeq_sandbox_documents_tax_observation_check,
  add constraint erp_wafeq_sandbox_documents_tax_observation_check
    check (tax_observation in ('not_reported','unexpected','unavailable',
      'simulated_reporting','simulated_reported','simulated_rejected','simulated_withdrawn','simulated_unresolved')),
  add column tracking_reason text check (tracking_reason in (
    'permission','rate_limit','not_found','network','provider_error','invalid_response',
    'missing_identity','identity_conflict','duplicate_match','currency_conflict','missing_amount',
    'amount_conflict','missing_delivery','missing_report','report_pending','report_problem',
    'route_conflict','delivery_problem','document_problem','amount_mismatch'));
comment on column public.erp_wafeq_sandbox_documents.tracking_reason
  is 'Allowlisted reason for the latest sandbox lookup. Never contains provider payloads or credentials.';
commit;
