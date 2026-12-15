-- M18 recovery candidate: disposable local Supabase only. Do not deploy.
-- Removing a verified authenticator is a security boundary, not merely an
-- enrollment change. Auth admin factor deletion does not revoke all sessions.
begin;
create table erp_private.mfa_session_cutoffs (
 user_id uuid primary key,
 revoked_before timestamptz not null
);
alter table erp_private.mfa_session_cutoffs enable row level security;
revoke all on erp_private.mfa_session_cutoffs from public, anon, authenticated, service_role;

create function erp_private.record_mfa_revocation() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
begin
 if old.status = 'verified' then
   if tg_op = 'DELETE' or new.status is distinct from old.status then
     insert into erp_private.mfa_session_cutoffs(user_id,revoked_before)
     values(old.user_id,clock_timestamp())
     on conflict(user_id) do update
     set revoked_before=greatest(mfa_session_cutoffs.revoked_before,excluded.revoked_before);
   end if;
 end if;
 return null;
end $$;
revoke all on function erp_private.record_mfa_revocation() from public,anon,authenticated,service_role;
create trigger erp_mfa_session_revocation
after delete or update of status on auth.mfa_factors
for each row execute function erp_private.record_mfa_revocation();

-- Both access gates already require a genuine session tied to the JWT user.
-- Invalidate all sessions created before recovery, including pre-enrollment
-- password-only sessions that might otherwise become usable again.
do $patch$
declare r record; d text; anchor text:='where s.id=sid::uuid and s.user_id=u';
begin
 for r in select oid from pg_proc where oid in (
 'erp_private.current_erp_user_session()'::regprocedure,
 'erp_private.current_live_admin_session(integer)'::regprocedure)
 loop
   d:=pg_get_functiondef(r.oid);
   if position(anchor in d)=0 then raise exception 'Unexpected session function baseline'; end if;
   execute replace(d,anchor,anchor||'
 and not exists(select 1 from erp_private.mfa_session_cutoffs cutoff
 where cutoff.user_id=u and (s.created_at is null or s.created_at<=cutoff.revoked_before))');
 end loop;
end $patch$;
commit;
