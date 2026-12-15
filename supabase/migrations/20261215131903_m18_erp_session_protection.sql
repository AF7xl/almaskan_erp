-- M18.1: candidate for disposable database testing only.
-- Restrictive policies add session checks without granting additional rights.
begin;
create function erp_private.current_erp_user_session() returns boolean
language plpgsql stable security definer set search_path=pg_catalog as $$
declare u uuid:=auth.uid(); j jsonb:=auth.jwt(); sid text;
begin
 sid:=j->>'session_id';
 if u is null or j->>'role' is distinct from 'authenticated'
 or coalesce(j->>'is_anonymous','false')<>'false'
 or coalesce(sid,'') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then return false;end if;
 return exists(select 1 from auth.sessions s join auth.users au on au.id=s.user_id
 where s.id=sid::uuid and s.user_id=u
 and (s.not_after is null or s.not_after>statement_timestamp())
 and (au.banned_until is null or au.banned_until<=statement_timestamp()) and au.deleted_at is null);
end $$;
revoke all on function erp_private.current_erp_user_session() from public,anon,authenticated,service_role;
grant execute on function erp_private.current_erp_user_session() to authenticated;
create policy m18_member_live_session on public.erp_members
 as restrictive for select to authenticated
 using ((select erp_private.current_erp_user_session()));
create policy m18_access_live_session on public.erp_company_access
 as restrictive for select to authenticated
 using (public.erp_current_live_admin_session(company_id));
-- The original path, document and immutability checks still apply.
create policy m18_storage_live_session on storage.objects
 as restrictive for all to authenticated
 using (case when bucket_id not in ('erp-company-assets','erp-expense-files','erp-issued-pdfs','erp-project-files') then true
 when name ~ '^[1-9][0-9]{0,8}/' then public.erp_current_live_admin_session(split_part(name,'/',1)::integer)
 else false end)
 with check (case when bucket_id not in ('erp-company-assets','erp-expense-files','erp-issued-pdfs','erp-project-files') then true
 when name ~ '^[1-9][0-9]{0,8}/' then public.erp_current_live_admin_session(split_part(name,'/',1)::integer)
 else false end);
commit;
