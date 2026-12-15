-- Company-scoped reusable text options. Existing default fields and issued
-- document snapshots remain unchanged.
begin;
create table public.erp_document_wording_options(
 id uuid primary key default gen_random_uuid(),
 company_id integer not null references public.erp_company(id),
 kind text not null check(kind in ('quotation_subject','quotation_notes','quotation_terms','invoice_subject','invoice_notes','tax_subject','tax_notes')),
 value text not null check(value=btrim(value) and length(value) between 1 and 5000),
 check(kind not in ('quotation_subject','invoice_subject','tax_subject') or length(value)<=250),
 created_at timestamptz not null default now()
);
create unique index erp_document_wording_unique on public.erp_document_wording_options(company_id,kind,md5(lower(value)));
alter table public.erp_document_wording_options enable row level security;
revoke all on public.erp_document_wording_options from public,anon,authenticated,service_role;
grant select,insert,delete on public.erp_document_wording_options to authenticated;
grant update(value) on public.erp_document_wording_options to authenticated;
create policy wording_read on public.erp_document_wording_options for select to authenticated using(public.erp_current_live_admin_session(company_id));
create policy wording_insert on public.erp_document_wording_options for insert to authenticated with check(public.erp_current_live_admin_session(company_id));
create policy wording_edit on public.erp_document_wording_options for update to authenticated using(public.erp_current_live_admin_session(company_id)) with check(public.erp_current_live_admin_session(company_id));
create policy wording_delete on public.erp_document_wording_options for delete to authenticated using(public.erp_current_live_admin_session(company_id));
notify pgrst, 'reload schema';
commit;
