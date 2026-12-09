begin;
alter policy erp_project_files_read on storage.objects using (bucket_id='erp-project-files' and storage.objects.name ~ '^[12]/[0-9a-f-]{36}/[0-9a-f-]{36}_[A-Za-z0-9_.-]{1,120}\.(pdf|png|jpg|jpeg)$' and exists(select 1 from public.erp_projects p where p.company_id::text=split_part(storage.objects.name,'/',1) and p.id::text=split_part(storage.objects.name,'/',2)));
alter policy erp_project_files_create on storage.objects with check (bucket_id='erp-project-files' and storage.objects.name ~ '^[12]/[0-9a-f-]{36}/[0-9a-f-]{36}_[A-Za-z0-9_.-]{1,120}\.(pdf|png|jpg|jpeg)$' and exists(select 1 from public.erp_projects p where p.company_id::text=split_part(storage.objects.name,'/',1) and p.id::text=split_part(storage.objects.name,'/',2)));
commit;
