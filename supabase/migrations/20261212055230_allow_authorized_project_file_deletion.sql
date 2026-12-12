begin;
-- Allow physical removal of user-uploaded project files only. Financial
-- evidence, issued PDF archives and versioned company assets stay immutable.
create policy erp_project_files_delete on storage.objects
for delete to authenticated using (
  bucket_id='erp-project-files'
  and storage.objects.name ~ '^[12]/[0-9a-f-]{36}/[0-9a-f-]{36}_[A-Za-z0-9_.-]{1,120}\.(pdf|png|jpg|jpeg)$'
  and exists (
    select 1 from public.erp_projects p
    join public.erp_company_access a on a.company_id=p.company_id
    join public.erp_members m on m.user_id=a.user_id
    where p.company_id::text=split_part(storage.objects.name,'/',1)
      and p.id::text=split_part(storage.objects.name,'/',2)
      and a.user_id=(select auth.uid()) and m.active and m.role='admin'
  )
);
commit;
