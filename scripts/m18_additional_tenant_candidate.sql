-- M18.2 candidate only: allow explicitly provisioned additional companies.
-- No public onboarding, grants, role changes or existing record rewrites.
begin;
alter table public.erp_company add constraint erp_company_positive_id_check check(id between 1 and 999999999);
alter table public.erp_company drop constraint erp_company_id_check;
-- New companies must have explicit identity, not inherited Al Maskan defaults.
alter table public.erp_company alter column id drop default;
alter table public.erp_company alter column short_name drop default;
alter table public.erp_company alter column quotation_subject set default '';
alter table public.erp_company alter column invoice_subject set default '';
-- Expand only the numeric prefix of the existing path validators.
-- Preserve the independent restrictive live-session policy from M18.1.
do $m18$
declare r record; n integer:=0; q text; w text; d text;
begin
 for r in select * from pg_policies where schemaname='storage' and tablename='objects'
 and policyname in ('erp_company_assets_create','erp_company_assets_read','erp_expense_files_create','erp_expense_files_read','erp_issued_pdf_create','erp_issued_pdf_read','erp_project_files_read','erp_project_files_delete')
 loop
  q:=replace(r.qual,'^[12]/','^[1-9][0-9]{0,8}/');
  w:=replace(r.with_check,'^[12]/','^[1-9][0-9]{0,8}/');
  if q is not distinct from r.qual and w is not distinct from r.with_check then raise exception 'Unexpected storage policy baseline: %',r.policyname;end if;
  execute format('alter policy %I on storage.objects%s%s',r.policyname,
    case when q is null then '' else ' using ('||q||')' end,
    case when w is null then '' else ' with check ('||w||')' end);
  n:=n+1;
 end loop;
 if n<>8 then raise exception 'Unexpected policy count %',n;end if;
 for r in select oid from pg_proc where oid in ('public.erp_current_document_assets(integer)'::regprocedure,'erp_private.lock_project_file_reference(text)'::regprocedure)
 loop
  d:=pg_get_functiondef(r.oid);
  if position('^[12]/' in d)=0 then raise exception 'Unexpected function baseline';end if;
  execute replace(d,'^[12]/','^[1-9][0-9]{0,8}/');
 end loop;
end $m18$;
commit;
