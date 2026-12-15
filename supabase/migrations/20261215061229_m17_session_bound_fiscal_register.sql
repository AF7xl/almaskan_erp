-- M17: session-bound read-only fiscal register, validated by disposable SQL and signed JWT HTTP tests.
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
notify pgrst, 'reload schema';
commit;
