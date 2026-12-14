begin;
alter table public.erp_wafeq_erp_test
 add column xml_status text not null default 'pending' check(xml_status in ('pending','matched','mismatch','unavailable')),
 add column xml_checked_at timestamptz,
 add column xml_sha256 text check(xml_sha256 is null or xml_sha256 ~ '^[a-f0-9]{64}$'),
 add column xml_result jsonb check(xml_result is null or (jsonb_typeof(xml_result)='object' and octet_length(xml_result::text)<=8192)),
 add constraint erp_test_xml_evidence_guard check(
 (xml_status='pending' and xml_checked_at is null and xml_sha256 is null and xml_result is null)
 or (status='accepted' and xml_status<>'pending' and xml_checked_at is not null and xml_result is not null
 and xml_result->>'status'=xml_status and (xml_status not in ('matched','mismatch') or xml_sha256 is not null)));
grant update(xml_status,xml_checked_at,xml_sha256,xml_result) on public.erp_wafeq_erp_test to service_role;
commit;
