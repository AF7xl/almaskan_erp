-- M18 file quarantine candidate: disposable CI only, project attachments only.
-- Applied AFTER existing workflow acceptance. Do not deploy without a scanner,
-- promotion worker, status UI, quota/cleanup controls and staged rollout.
begin;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('erp-project-quarantine','erp-project-quarantine',false,6291456,
 array['application/pdf','image/png','image/jpeg']);
-- Reuse the current project ownership/path validator AND live session check.
create policy m18_project_quarantine_insert on storage.objects
 for insert to authenticated with check(
 bucket_id='erp-project-quarantine' and
 case when name ~ '^[1-9][0-9]{0,8}/' then
 public.erp_current_live_admin_session(split_part(name,'/',1)::integer)
 and erp_private.lock_project_file_reference(name)
 else false end);
-- Restrictive policy denies all client reads, replacements and deletions,
-- even if a future broad permissive policy is accidentally added.
create policy m18_quarantine_client_boundary on storage.objects
 as restrictive for all to authenticated,anon
 using(bucket_id<>'erp-project-quarantine')
 with check(case when bucket_id='erp-project-quarantine' then
 case when name ~ '^[1-9][0-9]{0,8}/' then
 public.erp_current_live_admin_session(split_part(name,'/',1)::integer)
 else false end
 else true end);
-- A direct upload into the approved project bucket must never bypass scanning.
-- No changes to existing project file reads/deletes, other buckets, or service.
create policy m18_no_direct_project_upload on storage.objects
 as restrictive for insert to authenticated,anon
 with check(bucket_id<>'erp-project-files');
commit;
