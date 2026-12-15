-- Verified incoming accounting functions, staged with every application EXECUTE grant revoked.
-- No activation, no new data access, and no change to any release flag.
-- Separate reviewed activation migration and transport acceptance required.
begin;
-- Underlying owner-only functions retain existing accounting checks.
create function erp_private.session_supplier_payment(p_company integer,p_document uuid,p_request uuid,p_amount bigint,p_date date,p_reference text,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
begin
 if p_confirmed is distinct from true or public.erp_current_live_admin_session(p_company) is distinct from true then raise exception 'Current authorized confirmation required' using errcode='42501';end if;
 return public.erp_record_supplier_payment(p_company,auth.uid(),p_document,p_request,p_amount,p_date,p_reference);
end $$;
create function erp_private.session_supplier_reversal(p_company integer,p_payment uuid,p_reason text,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
begin
 if p_confirmed is distinct from true or public.erp_current_live_admin_session(p_company) is distinct from true then raise exception 'Current authorized confirmation required' using errcode='42501';end if;
 return public.erp_reverse_supplier_payment(p_company,auth.uid(),p_payment,p_reason);
end $$;
revoke all on function erp_private.session_supplier_payment(integer,uuid,uuid,bigint,date,text,boolean),erp_private.session_supplier_reversal(integer,uuid,text,boolean) from public,anon,authenticated,service_role;
create function public.erp_session_supplier_payment(p_company integer,p_document uuid,p_request uuid,p_amount bigint,p_date date,p_reference text,p_confirmed boolean)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.session_supplier_payment(p_company,p_document,p_request,p_amount,p_date,p_reference,p_confirmed);
create function public.erp_session_supplier_reversal(p_company integer,p_payment uuid,p_reason text,p_confirmed boolean)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.session_supplier_reversal(p_company,p_payment,p_reason,p_confirmed);
revoke all on function public.erp_session_supplier_payment(integer,uuid,uuid,bigint,date,text,boolean),public.erp_session_supplier_reversal(integer,uuid,text,boolean) from public,anon,authenticated,service_role;
create function erp_private.session_incoming_review(p_company integer,p_document uuid,p_hash text,p_decision text,p_reason text,p_project uuid,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $m17$
begin
 if p_confirmed is distinct from true or public.erp_current_live_admin_session(p_company) is distinct from true then raise exception 'Current authorized confirmation required' using errcode='42501';end if;
 return public.erp_incoming_review(p_company,auth.uid(),p_document,p_hash,p_decision,p_reason,p_project);
end $m17$;
revoke all on function erp_private.session_incoming_review(integer,uuid,text,text,text,uuid,boolean) from public,anon,authenticated,service_role;
create function public.erp_session_incoming_review(p_company integer,p_document uuid,p_hash text,p_decision text,p_reason text,p_project uuid,p_confirmed boolean)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.session_incoming_review(p_company,p_document,p_hash,p_decision,p_reason,p_project,p_confirmed);
revoke all on function public.erp_session_incoming_review(integer,uuid,text,text,text,uuid,boolean) from public,anon,authenticated,service_role;

create function erp_private.session_incoming_vat(p_company integer,p_document uuid,p_hash text,p_recoverable bigint,p_reference text,p_supply boolean,p_period boolean,p_payment boolean,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $m17$
begin
 if p_confirmed is distinct from true or public.erp_current_live_admin_session(p_company) is distinct from true then raise exception 'Current authorized confirmation required' using errcode='42501';end if;
 return public.erp_review_incoming_vat(p_company,auth.uid(),p_document,p_hash,p_recoverable,p_reference,p_supply,p_period,p_payment);
end $m17$;
revoke all on function erp_private.session_incoming_vat(integer,uuid,text,bigint,text,boolean,boolean,boolean,boolean) from public,anon,authenticated,service_role;
create function public.erp_session_incoming_vat(p_company integer,p_document uuid,p_hash text,p_recoverable bigint,p_reference text,p_supply boolean,p_period boolean,p_payment boolean,p_confirmed boolean)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.session_incoming_vat(p_company,p_document,p_hash,p_recoverable,p_reference,p_supply,p_period,p_payment,p_confirmed);
revoke all on function public.erp_session_incoming_vat(integer,uuid,text,bigint,text,boolean,boolean,boolean,boolean) from public,anon,authenticated,service_role;

create function erp_private.session_incoming_expense(p_company integer,p_document uuid,p_hash text,p_kind text,p_description text,p_allocations jsonb,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $m17$
begin
 if p_confirmed is distinct from true or public.erp_current_live_admin_session(p_company) is distinct from true then raise exception 'Current authorized confirmation required' using errcode='42501';end if;
 return public.erp_post_incoming_expense(p_company,auth.uid(),p_document,p_hash,p_kind,p_description,p_allocations);
end $m17$;
revoke all on function erp_private.session_incoming_expense(integer,uuid,text,text,text,jsonb,boolean) from public,anon,authenticated,service_role;
create function public.erp_session_incoming_expense(p_company integer,p_document uuid,p_hash text,p_kind text,p_description text,p_allocations jsonb,p_confirmed boolean)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.session_incoming_expense(p_company,p_document,p_hash,p_kind,p_description,p_allocations,p_confirmed);
revoke all on function public.erp_session_incoming_expense(integer,uuid,text,text,text,jsonb,boolean) from public,anon,authenticated,service_role;

notify pgrst, 'reload schema';
commit;
