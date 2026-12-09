begin;
create index if not exists erp_invoice_credits_project_idx on public.erp_invoice_credits(company_id,project_id);
create index if not exists erp_invoices_quote_idx on public.erp_invoices(company_id,quote_id);
create index if not exists erp_members_company_idx on public.erp_members(company_id);
create index if not exists erp_quotes_previous_idx on public.erp_quotes(company_id,previous_id);
commit;
