begin;
-- Only a boolean is exposed. No access to auth.sessions or auth.users rows,
-- no user/session id accepted as an argument, and no financial writes.
create function erp_private.current_live_admin_session(p_company integer)
returns boolean language plpgsql stable security definer set search_path=pg_catalog as $$
declare u uuid:=auth.uid(); j jsonb:=auth.jwt(); sid text;
begin
 sid:=j->>'session_id';
 if u is null or p_company is null or p_company<=0 or j->>'role' is distinct from 'authenticated'
 or coalesce(j->>'is_anonymous','false')<>'false'
 or coalesce(sid,'') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then return false;end if;
 return exists(
 select 1 from auth.sessions s join auth.users au on au.id=s.user_id
 join public.erp_members m on m.user_id=s.user_id and m.active and m.role='admin'
 join public.erp_company_access a on a.user_id=m.user_id and a.company_id=p_company
 where s.id=sid::uuid and s.user_id=u and (s.not_after is null or s.not_after>statement_timestamp())
 and (au.banned_until is null or au.banned_until<=statement_timestamp()) and au.deleted_at is null
 );
end $$;
revoke all on function erp_private.current_live_admin_session(integer) from public,anon,authenticated,service_role;
grant execute on function erp_private.current_live_admin_session(integer) to authenticated;
-- SQL-standard parsed body binds the private function at creation, without
-- granting USAGE on erp_private or exposing it via PostgREST.
create function public.erp_current_live_admin_session(p_company integer)
returns boolean language sql stable security invoker set search_path=pg_catalog
return erp_private.current_live_admin_session(p_company);
revoke all on function public.erp_current_live_admin_session(integer) from public,anon,authenticated,service_role;
grant execute on function public.erp_current_live_admin_session(integer) to authenticated;
commit;