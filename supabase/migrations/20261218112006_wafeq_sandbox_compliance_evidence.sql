-- Customer sandbox only: preserve old test copies; force fresh strict validation
-- before sending any legacy unsent draft. No accounting or live table changes.
begin;
alter table public.erp_wafeq_sandbox_documents
  add column scenario text not null default 'delivery' check (scenario in ('delivery','reporting_only','directory_unavailable')),
  add column document_kind text not null default 'invoice' check (document_kind in ('invoice','credit_note')),
  add column parent_sandbox_id uuid unique,
  add column validation_contract_version integer not null default 0 check (validation_contract_version in (0,2)),
  add column validation_route text check (validation_route in ('delivery','reporting_only','undeliverable','unconfirmed')),
  add column tracking_state text not null default 'not_checked' check (tracking_state in ('not_checked','verified','unavailable','needs_review')),
  add column tracking_checked_at timestamptz,
  add column tax_observation text not null default 'unavailable' check (tax_observation in ('not_reported','unexpected','unavailable')),
  add column xml_status text not null default 'not_checked' check (xml_status in ('not_checked','matched','mismatch','unavailable')),
  add column xml_checked_at timestamptz,
  add column xml_sha256 text check (xml_sha256 ~ '^[a-f0-9]{64}$'),
  add column xml_result jsonb check (jsonb_typeof(xml_result)='object'),
  add constraint sandbox_xml_evidence_present check (xml_status not in ('matched','mismatch') or (xml_sha256 is not null and xml_checked_at is not null and xml_result is not null)),
  add constraint sandbox_credit_parent check ((document_kind='invoice' and parent_sandbox_id is null) or (document_kind='credit_note' and parent_sandbox_id is not null and parent_sandbox_id<>id and scenario='delivery')),
  add constraint sandbox_strict_validation_route check (validation_contract_version=0 or (scenario<>'directory_unavailable' and validation_route=scenario and validation_route is not null and validated_at is not null));

-- The generated old constraint name is truncated by PostgreSQL. Discover
-- the exact unique constraint by columns instead of guessing its name.
do $$
declare old_name text;
begin
  select c.conname into strict old_name
  from pg_catalog.pg_constraint c
  where c.conrelid='public.erp_wafeq_sandbox_documents'::regclass
    and c.contype='u'
    and (select array_agg(a.attname::text order by u.ord)
         from unnest(c.conkey) with ordinality u(attnum,ord)
         join pg_catalog.pg_attribute a on a.attrelid=c.conrelid and a.attnum=u.attnum)
        =array['company_id','connection_attempt_id','grant_id','source_invoice_id','source_version']::text[];
  execute format('alter table public.erp_wafeq_sandbox_documents drop constraint %I',old_name);
end $$;
alter table public.erp_wafeq_sandbox_documents add constraint sandbox_copy_scenario_unique
  unique(company_id,connection_attempt_id,grant_id,source_invoice_id,source_version,scenario,document_kind);
alter table public.erp_wafeq_sandbox_documents
  add constraint sandbox_parent_scope_unique unique(id,company_id,connection_attempt_id,grant_id,taxpayer_id),
  add constraint sandbox_credit_parent_scope foreign key(parent_sandbox_id,company_id,connection_attempt_id,grant_id,taxpayer_id)
    references public.erp_wafeq_sandbox_documents(id,company_id,connection_attempt_id,grant_id,taxpayer_id) on delete restrict;
commit;
