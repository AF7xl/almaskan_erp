begin;
alter table public.erp_wafeq_sandbox_documents
  add column source_kind text not null default 'erp_invoice' check (source_kind in ('erp_invoice','practice')),
  add constraint sandbox_practice_source check (source_kind<>'practice' or document_kind='credit_note' or (source_invoice_id=id and source_version=0));
-- A fixed, independent practice document per route and authorization.
create unique index sandbox_one_practice_per_scenario on public.erp_wafeq_sandbox_documents(company_id,connection_attempt_id,grant_id,scenario)
  where source_kind='practice' and document_kind='invoice';
commit;
