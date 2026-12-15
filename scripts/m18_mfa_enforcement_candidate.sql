-- M18.3 candidate: opt-in MFA enforcement for verified factors only.
-- Do not deploy until the compatible login challenge is accepted.
begin;
do $mfa$
declare r record; d text; anchor text:='return exists(';
begin
 for r in select oid from pg_proc where oid in (
 'erp_private.current_erp_user_session()'::regprocedure,
 'erp_private.current_live_admin_session(integer)'::regprocedure)
 loop
 d:=pg_get_functiondef(r.oid);
 if position(anchor in d)=0 then raise exception 'Unexpected session function baseline';end if;
 -- u and j are already initialized by both verified session helpers.
 execute replace(d,anchor,'if coalesce(j->>''aal'',''aal1'')<>''aal2'' and exists(
 select 1 from auth.mfa_factors f where f.user_id=u and f.status=''verified''
 ) then return false;end if;
 return exists(');
 end loop;
end $mfa$;
commit;
