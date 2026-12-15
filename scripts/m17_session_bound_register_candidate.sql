-- M17 runtime authorization candidate, disposable local database ONLY.
-- No migration or production grants. Default mode rolls back; HTTP mode
-- is installed only on the disposable CI stack and removed by its cleanup trap.
\set ON_ERROR_STOP on
begin;
create function erp_private.session_live_register(p_company integer,p_register text)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare actor uuid:=auth.uid();
begin
 if actor is null or public.erp_current_live_admin_session(p_company) is distinct from true then
   raise exception 'Current company administrator session required' using errcode='42501';
 end if;
 -- Fixed dispatch only; no caller-supplied actor, table name or dynamic SQL.
 case p_register
 when 'outgoing' then return public.erp_list_live_submission_status(p_company,actor);
 when 'credit' then return public.erp_list_einvoice_credit_workspace(p_company,actor);
 when 'incoming' then return public.erp_list_incoming_workspace(p_company,actor);
 when 'payables' then return public.erp_list_supplier_payables(p_company,actor);
 else raise exception 'Unsupported register' using errcode='22023';
 end case;
end $$;
revoke all on function erp_private.session_live_register(integer,text) from public,anon,authenticated,service_role;
grant execute on function erp_private.session_live_register(integer,text) to authenticated;
create function public.erp_session_live_register(p_company integer,p_register text)
returns jsonb language sql stable security invoker set search_path=pg_catalog
return erp_private.session_live_register(p_company,p_register);
revoke all on function public.erp_session_live_register(integer,text) from public,anon,authenticated,service_role;
grant execute on function public.erp_session_live_register(integer,text) to authenticated;

\if :{?install_for_http}
notify pgrst, 'reload schema';
commit;
\else
-- Pick real sessions of local synthetic test users. SQL claims emulate the
-- PostgREST transaction context; separate HTTP tests verify JWT signatures.
select jsonb_build_object('sub',u.id,'session_id',s.id,'role','authenticated','is_anonymous',false)::text as a_claims
from auth.users u join auth.sessions s on s.user_id=u.id
where u.email like 'ci-a-%@example.com' order by s.created_at desc limit 1 \gset
select jsonb_build_object('sub',u.id,'session_id',s.id,'role','authenticated','is_anonymous',false)::text as b_claims
from auth.users u join auth.sessions s on s.user_id=u.id
where u.email like 'ci-b-%@example.com' order by s.created_at desc limit 1 \gset

do $$
begin
 if has_function_privilege('anon','public.erp_session_live_register(integer,text)','execute')
 or has_function_privilege('service_role','public.erp_session_live_register(integer,text)','execute')
 or not has_function_privilege('authenticated','public.erp_session_live_register(integer,text)','execute')
 or has_schema_privilege('authenticated','erp_private','usage')
 or has_function_privilege('authenticated','public.erp_list_live_submission_status(integer,uuid)','execute')
 then raise exception 'Session register privilege boundary invalid';end if;
end $$;

set local role authenticated;
select set_config('request.jwt.claims', :'a_claims',true);
do $$
declare reg text; result jsonb;
begin
 foreach reg in array array['outgoing','credit','incoming','payables'] loop
   result:=public.erp_session_live_register(1,reg);
   if result->>'company_id' is distinct from '1' or result->>'environment' is distinct from 'live' then
      raise exception 'Incorrect register scope: %',reg;
   end if;
   begin
      perform public.erp_session_live_register(2,reg);
      raise exception 'Foreign company register accepted: %',reg;
   exception when insufficient_privilege then null;
   end;
 end loop;
 begin
   perform public.erp_session_live_register(1,'erp_live_claim_submission');
   raise exception 'Unsupported dispatch accepted';
 exception when invalid_parameter_value then null;
 end;
 begin
   perform erp_private.session_live_register(1,'outgoing');
   raise exception 'Private function directly accessible';
 exception when insufficient_privilege then null;
 end;
end $$;
select set_config('request.jwt.claims', :'b_claims',true);
do $$
begin
 if public.erp_session_live_register(2,'outgoing')->>'company_id' is distinct from '2' then
   raise exception 'Second company denied';
 end if;
 begin
   perform public.erp_session_live_register(1,'outgoing');
   raise exception 'Reverse tenant access accepted';
 exception when insufficient_privilege then null;
 end;
end $$;
reset role;
-- Revocation must invalidate previously issued claims without waiting for expiry.
update public.erp_members set active=false where user_id=(:'a_claims'::jsonb->>'sub')::uuid;
set local role authenticated;
select set_config('request.jwt.claims', :'a_claims',true);
do $$
begin
 begin
   perform public.erp_session_live_register(1,'outgoing');
   raise exception 'Disabled member read register';
 exception when insufficient_privilege then null;
 end;
end $$;
reset role;
rollback;
select 'M17_SESSION_BOUND_REGISTER_CANDIDATE_PASS' as result;
\endif
