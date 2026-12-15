-- Disposable local database candidate only. No login, no credentials,
-- no REST exposure, no role membership grants and no production activation.
\set ON_ERROR_STOP on
begin;
create role m17_tracking_worker_candidate nologin noinherit nosuperuser nocreatedb nocreaterole noreplication nobypassrls;
create role m17_incoming_worker_candidate nologin noinherit nosuperuser nocreatedb nocreaterole noreplication nobypassrls;
create schema erp_worker_candidate;
revoke all on schema erp_worker_candidate from public,anon,authenticated,service_role;
grant usage on schema erp_worker_candidate to m17_tracking_worker_candidate,m17_incoming_worker_candidate;
create function erp_worker_candidate.erp_live_claim_next_tracking() returns jsonb
language sql security definer set search_path=pg_catalog
return public.erp_live_claim_next_tracking();
revoke all on function erp_worker_candidate.erp_live_claim_next_tracking() from public,anon,authenticated,service_role;
grant execute on function erp_worker_candidate.erp_live_claim_next_tracking() to m17_tracking_worker_candidate;
create function erp_worker_candidate.erp_live_tracking_lease_active(p_company integer,p_submission uuid,p_lease uuid) returns boolean
language sql security definer set search_path=pg_catalog
return public.erp_live_tracking_lease_active(p_company,p_submission,p_lease);
revoke all on function erp_worker_candidate.erp_live_tracking_lease_active(integer,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function erp_worker_candidate.erp_live_tracking_lease_active(integer,uuid,uuid) to m17_tracking_worker_candidate;
create function erp_worker_candidate.erp_live_finish_tracking(p_company integer,p_submission uuid,p_lease uuid,p_http integer,p_raw jsonb,p_retry_after integer) returns jsonb
language sql security definer set search_path=pg_catalog
return public.erp_live_finish_tracking(p_company,p_submission,p_lease,p_http,p_raw,p_retry_after);
revoke all on function erp_worker_candidate.erp_live_finish_tracking(integer,uuid,uuid,integer,jsonb,integer) from public,anon,authenticated,service_role;
grant execute on function erp_worker_candidate.erp_live_finish_tracking(integer,uuid,uuid,integer,jsonb,integer) to m17_tracking_worker_candidate;
create function erp_worker_candidate.erp_claim_credit_check() returns jsonb
language sql security definer set search_path=pg_catalog
return public.erp_claim_credit_check();
revoke all on function erp_worker_candidate.erp_claim_credit_check() from public,anon,authenticated,service_role;
grant execute on function erp_worker_candidate.erp_claim_credit_check() to m17_tracking_worker_candidate;
create function erp_worker_candidate.erp_credit_check_active(p_company integer,p_draft uuid,p_lease uuid) returns boolean
language sql security definer set search_path=pg_catalog
return public.erp_credit_check_active(p_company,p_draft,p_lease);
revoke all on function erp_worker_candidate.erp_credit_check_active(integer,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function erp_worker_candidate.erp_credit_check_active(integer,uuid,uuid) to m17_tracking_worker_candidate;
create function erp_worker_candidate.erp_finish_credit_check_xml(p_company integer,p_draft uuid,p_lease uuid,p_receipt_http integer,p_receipt jsonb,p_doc_http integer,p_doc jsonb,p_retry_after integer,p_xml text,p_sha text) returns jsonb
language sql security definer set search_path=pg_catalog
return public.erp_finish_credit_check_xml(p_company,p_draft,p_lease,p_receipt_http,p_receipt,p_doc_http,p_doc,p_retry_after,p_xml,p_sha);
revoke all on function erp_worker_candidate.erp_finish_credit_check_xml(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer,text,text) from public,anon,authenticated,service_role;
grant execute on function erp_worker_candidate.erp_finish_credit_check_xml(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer,text,text) to m17_tracking_worker_candidate;
create function erp_worker_candidate.erp_live_claim_recovery() returns jsonb
language sql security definer set search_path=pg_catalog
return public.erp_live_claim_recovery();
revoke all on function erp_worker_candidate.erp_live_claim_recovery() from public,anon,authenticated,service_role;
grant execute on function erp_worker_candidate.erp_live_claim_recovery() to m17_tracking_worker_candidate;
create function erp_worker_candidate.erp_live_recovery_lease_active(p_company integer,p_submission uuid,p_lease uuid) returns boolean
language sql security definer set search_path=pg_catalog
return public.erp_live_recovery_lease_active(p_company,p_submission,p_lease);
revoke all on function erp_worker_candidate.erp_live_recovery_lease_active(integer,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function erp_worker_candidate.erp_live_recovery_lease_active(integer,uuid,uuid) to m17_tracking_worker_candidate;
create function erp_worker_candidate.erp_live_finish_recovery(p_company integer,p_submission uuid,p_lease uuid,p_receipt_http integer,p_receipt jsonb,p_document_http integer,p_document jsonb,p_retry_after integer) returns jsonb
language sql security definer set search_path=pg_catalog
return public.erp_live_finish_recovery(p_company,p_submission,p_lease,p_receipt_http,p_receipt,p_document_http,p_document,p_retry_after);
revoke all on function erp_worker_candidate.erp_live_finish_recovery(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer) from public,anon,authenticated,service_role;
grant execute on function erp_worker_candidate.erp_live_finish_recovery(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer) to m17_tracking_worker_candidate;
create function erp_worker_candidate.erp_incoming_claim_sync() returns jsonb
language sql security definer set search_path=pg_catalog
return public.erp_incoming_claim_sync();
revoke all on function erp_worker_candidate.erp_incoming_claim_sync() from public,anon,authenticated,service_role;
grant execute on function erp_worker_candidate.erp_incoming_claim_sync() to m17_incoming_worker_candidate;
create function erp_worker_candidate.erp_incoming_sync_grant(p_company integer,p_user uuid,p_attempt uuid,p_lease uuid) returns jsonb
language sql security definer set search_path=pg_catalog
return public.erp_incoming_sync_grant(p_company,p_user,p_attempt,p_lease);
revoke all on function erp_worker_candidate.erp_incoming_sync_grant(integer,uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function erp_worker_candidate.erp_incoming_sync_grant(integer,uuid,uuid,uuid) to m17_incoming_worker_candidate;
create function erp_worker_candidate.erp_incoming_sync_ingest(p_company integer,p_user uuid,p_attempt uuid,p_lease uuid,p_meta jsonb,p_xml text) returns jsonb
language sql security definer set search_path=pg_catalog
return public.erp_incoming_sync_ingest(p_company,p_user,p_attempt,p_lease,p_meta,p_xml);
revoke all on function erp_worker_candidate.erp_incoming_sync_ingest(integer,uuid,uuid,uuid,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function erp_worker_candidate.erp_incoming_sync_ingest(integer,uuid,uuid,uuid,jsonb,text) to m17_incoming_worker_candidate;
create function erp_worker_candidate.erp_incoming_finish_sync(p_company integer,p_user uuid,p_attempt uuid,p_lease uuid,p_result jsonb) returns jsonb
language sql security definer set search_path=pg_catalog
return public.erp_incoming_finish_sync(p_company,p_user,p_attempt,p_lease,p_result);
revoke all on function erp_worker_candidate.erp_incoming_finish_sync(integer,uuid,uuid,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function erp_worker_candidate.erp_incoming_finish_sync(integer,uuid,uuid,uuid,jsonb) to m17_incoming_worker_candidate;
do $m17$
begin
  if not has_function_privilege('m17_tracking_worker_candidate','erp_worker_candidate.erp_live_claim_next_tracking()','execute')
 or has_function_privilege('m17_incoming_worker_candidate','erp_worker_candidate.erp_live_claim_next_tracking()','execute')
 or has_function_privilege('authenticated','erp_worker_candidate.erp_live_claim_next_tracking()','execute')
 or has_function_privilege('service_role','erp_worker_candidate.erp_live_claim_next_tracking()','execute')
 or has_function_privilege('anon','erp_worker_candidate.erp_live_claim_next_tracking()','execute')
 then raise exception 'Worker privilege mismatch: erp_live_claim_next_tracking'; end if;
 if not has_function_privilege('m17_tracking_worker_candidate','erp_worker_candidate.erp_live_tracking_lease_active(integer,uuid,uuid)','execute')
 or has_function_privilege('m17_incoming_worker_candidate','erp_worker_candidate.erp_live_tracking_lease_active(integer,uuid,uuid)','execute')
 or has_function_privilege('authenticated','erp_worker_candidate.erp_live_tracking_lease_active(integer,uuid,uuid)','execute')
 or has_function_privilege('service_role','erp_worker_candidate.erp_live_tracking_lease_active(integer,uuid,uuid)','execute')
 or has_function_privilege('anon','erp_worker_candidate.erp_live_tracking_lease_active(integer,uuid,uuid)','execute')
 then raise exception 'Worker privilege mismatch: erp_live_tracking_lease_active'; end if;
 if not has_function_privilege('m17_tracking_worker_candidate','erp_worker_candidate.erp_live_finish_tracking(integer,uuid,uuid,integer,jsonb,integer)','execute')
 or has_function_privilege('m17_incoming_worker_candidate','erp_worker_candidate.erp_live_finish_tracking(integer,uuid,uuid,integer,jsonb,integer)','execute')
 or has_function_privilege('authenticated','erp_worker_candidate.erp_live_finish_tracking(integer,uuid,uuid,integer,jsonb,integer)','execute')
 or has_function_privilege('service_role','erp_worker_candidate.erp_live_finish_tracking(integer,uuid,uuid,integer,jsonb,integer)','execute')
 or has_function_privilege('anon','erp_worker_candidate.erp_live_finish_tracking(integer,uuid,uuid,integer,jsonb,integer)','execute')
 then raise exception 'Worker privilege mismatch: erp_live_finish_tracking'; end if;
 if not has_function_privilege('m17_tracking_worker_candidate','erp_worker_candidate.erp_claim_credit_check()','execute')
 or has_function_privilege('m17_incoming_worker_candidate','erp_worker_candidate.erp_claim_credit_check()','execute')
 or has_function_privilege('authenticated','erp_worker_candidate.erp_claim_credit_check()','execute')
 or has_function_privilege('service_role','erp_worker_candidate.erp_claim_credit_check()','execute')
 or has_function_privilege('anon','erp_worker_candidate.erp_claim_credit_check()','execute')
 then raise exception 'Worker privilege mismatch: erp_claim_credit_check'; end if;
 if not has_function_privilege('m17_tracking_worker_candidate','erp_worker_candidate.erp_credit_check_active(integer,uuid,uuid)','execute')
 or has_function_privilege('m17_incoming_worker_candidate','erp_worker_candidate.erp_credit_check_active(integer,uuid,uuid)','execute')
 or has_function_privilege('authenticated','erp_worker_candidate.erp_credit_check_active(integer,uuid,uuid)','execute')
 or has_function_privilege('service_role','erp_worker_candidate.erp_credit_check_active(integer,uuid,uuid)','execute')
 or has_function_privilege('anon','erp_worker_candidate.erp_credit_check_active(integer,uuid,uuid)','execute')
 then raise exception 'Worker privilege mismatch: erp_credit_check_active'; end if;
 if not has_function_privilege('m17_tracking_worker_candidate','erp_worker_candidate.erp_finish_credit_check_xml(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer,text,text)','execute')
 or has_function_privilege('m17_incoming_worker_candidate','erp_worker_candidate.erp_finish_credit_check_xml(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer,text,text)','execute')
 or has_function_privilege('authenticated','erp_worker_candidate.erp_finish_credit_check_xml(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer,text,text)','execute')
 or has_function_privilege('service_role','erp_worker_candidate.erp_finish_credit_check_xml(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer,text,text)','execute')
 or has_function_privilege('anon','erp_worker_candidate.erp_finish_credit_check_xml(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer,text,text)','execute')
 then raise exception 'Worker privilege mismatch: erp_finish_credit_check_xml'; end if;
 if not has_function_privilege('m17_tracking_worker_candidate','erp_worker_candidate.erp_live_claim_recovery()','execute')
 or has_function_privilege('m17_incoming_worker_candidate','erp_worker_candidate.erp_live_claim_recovery()','execute')
 or has_function_privilege('authenticated','erp_worker_candidate.erp_live_claim_recovery()','execute')
 or has_function_privilege('service_role','erp_worker_candidate.erp_live_claim_recovery()','execute')
 or has_function_privilege('anon','erp_worker_candidate.erp_live_claim_recovery()','execute')
 then raise exception 'Worker privilege mismatch: erp_live_claim_recovery'; end if;
 if not has_function_privilege('m17_tracking_worker_candidate','erp_worker_candidate.erp_live_recovery_lease_active(integer,uuid,uuid)','execute')
 or has_function_privilege('m17_incoming_worker_candidate','erp_worker_candidate.erp_live_recovery_lease_active(integer,uuid,uuid)','execute')
 or has_function_privilege('authenticated','erp_worker_candidate.erp_live_recovery_lease_active(integer,uuid,uuid)','execute')
 or has_function_privilege('service_role','erp_worker_candidate.erp_live_recovery_lease_active(integer,uuid,uuid)','execute')
 or has_function_privilege('anon','erp_worker_candidate.erp_live_recovery_lease_active(integer,uuid,uuid)','execute')
 then raise exception 'Worker privilege mismatch: erp_live_recovery_lease_active'; end if;
 if not has_function_privilege('m17_tracking_worker_candidate','erp_worker_candidate.erp_live_finish_recovery(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer)','execute')
 or has_function_privilege('m17_incoming_worker_candidate','erp_worker_candidate.erp_live_finish_recovery(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer)','execute')
 or has_function_privilege('authenticated','erp_worker_candidate.erp_live_finish_recovery(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer)','execute')
 or has_function_privilege('service_role','erp_worker_candidate.erp_live_finish_recovery(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer)','execute')
 or has_function_privilege('anon','erp_worker_candidate.erp_live_finish_recovery(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer)','execute')
 then raise exception 'Worker privilege mismatch: erp_live_finish_recovery'; end if;
 if not has_function_privilege('m17_incoming_worker_candidate','erp_worker_candidate.erp_incoming_claim_sync()','execute')
 or has_function_privilege('m17_tracking_worker_candidate','erp_worker_candidate.erp_incoming_claim_sync()','execute')
 or has_function_privilege('authenticated','erp_worker_candidate.erp_incoming_claim_sync()','execute')
 or has_function_privilege('service_role','erp_worker_candidate.erp_incoming_claim_sync()','execute')
 or has_function_privilege('anon','erp_worker_candidate.erp_incoming_claim_sync()','execute')
 then raise exception 'Worker privilege mismatch: erp_incoming_claim_sync'; end if;
 if not has_function_privilege('m17_incoming_worker_candidate','erp_worker_candidate.erp_incoming_sync_grant(integer,uuid,uuid,uuid)','execute')
 or has_function_privilege('m17_tracking_worker_candidate','erp_worker_candidate.erp_incoming_sync_grant(integer,uuid,uuid,uuid)','execute')
 or has_function_privilege('authenticated','erp_worker_candidate.erp_incoming_sync_grant(integer,uuid,uuid,uuid)','execute')
 or has_function_privilege('service_role','erp_worker_candidate.erp_incoming_sync_grant(integer,uuid,uuid,uuid)','execute')
 or has_function_privilege('anon','erp_worker_candidate.erp_incoming_sync_grant(integer,uuid,uuid,uuid)','execute')
 then raise exception 'Worker privilege mismatch: erp_incoming_sync_grant'; end if;
 if not has_function_privilege('m17_incoming_worker_candidate','erp_worker_candidate.erp_incoming_sync_ingest(integer,uuid,uuid,uuid,jsonb,text)','execute')
 or has_function_privilege('m17_tracking_worker_candidate','erp_worker_candidate.erp_incoming_sync_ingest(integer,uuid,uuid,uuid,jsonb,text)','execute')
 or has_function_privilege('authenticated','erp_worker_candidate.erp_incoming_sync_ingest(integer,uuid,uuid,uuid,jsonb,text)','execute')
 or has_function_privilege('service_role','erp_worker_candidate.erp_incoming_sync_ingest(integer,uuid,uuid,uuid,jsonb,text)','execute')
 or has_function_privilege('anon','erp_worker_candidate.erp_incoming_sync_ingest(integer,uuid,uuid,uuid,jsonb,text)','execute')
 then raise exception 'Worker privilege mismatch: erp_incoming_sync_ingest'; end if;
 if not has_function_privilege('m17_incoming_worker_candidate','erp_worker_candidate.erp_incoming_finish_sync(integer,uuid,uuid,uuid,jsonb)','execute')
 or has_function_privilege('m17_tracking_worker_candidate','erp_worker_candidate.erp_incoming_finish_sync(integer,uuid,uuid,uuid,jsonb)','execute')
 or has_function_privilege('authenticated','erp_worker_candidate.erp_incoming_finish_sync(integer,uuid,uuid,uuid,jsonb)','execute')
 or has_function_privilege('service_role','erp_worker_candidate.erp_incoming_finish_sync(integer,uuid,uuid,uuid,jsonb)','execute')
 or has_function_privilege('anon','erp_worker_candidate.erp_incoming_finish_sync(integer,uuid,uuid,uuid,jsonb)','execute')
 then raise exception 'Worker privilege mismatch: erp_incoming_finish_sync'; end if;
 if exists(select 1 from pg_roles where rolname in ('m17_tracking_worker_candidate','m17_incoming_worker_candidate') and (rolcanlogin or rolsuper or rolbypassrls or rolcreaterole or rolcreatedb)) then raise exception 'Unsafe worker role attributes';end if;
 -- PG16+ automatically grants ADMIN to the non-superuser creator.
 -- Allow that fixture-owner grant only; no application or worker membership.
 if exists(select 1 from pg_auth_members a join pg_roles r on r.oid=a.roleid where r.rolname in ('m17_tracking_worker_candidate','m17_incoming_worker_candidate') and (a.member<>(select oid from pg_roles where rolname=current_user) or not a.admin_option or a.inherit_option)) then raise exception 'Unexpected worker role member';end if;
 if exists(select 1 from pg_auth_members a join pg_roles r on r.oid=a.member where r.rolname in ('m17_tracking_worker_candidate','m17_incoming_worker_candidate')) then raise exception 'Worker inherits an external role';end if;
 if exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind in ('r','p','v') and c.relname like 'erp_%' and (has_table_privilege('m17_tracking_worker_candidate',c.oid,'select,insert,update,delete,truncate') or has_table_privilege('m17_incoming_worker_candidate',c.oid,'select,insert,update,delete,truncate'))) then raise exception 'Worker has direct ERP table privileges';end if;
end $m17$;
-- Explicit SET permission only for the disposable fixture executor.
-- No inherited privilege; both grants roll back with the test.
grant m17_tracking_worker_candidate,m17_incoming_worker_candidate to current_user with inherit false,set true;
set local role m17_tracking_worker_candidate;
do $m17$
begin
 begin
  perform erp_worker_candidate.erp_live_claim_next_tracking();
  raise exception 'Locked worker claimed a job: erp_live_claim_next_tracking';
 exception when insufficient_privilege then null;end;
 begin
  perform erp_worker_candidate.erp_live_claim_recovery();
  raise exception 'Locked worker claimed a job: erp_live_claim_recovery';
 exception when insufficient_privilege then null;end;
 begin
  perform erp_worker_candidate.erp_claim_credit_check();
  raise exception 'Locked worker claimed a job: erp_claim_credit_check';
 exception when insufficient_privilege then null;end;
 begin
  perform erp_worker_candidate.erp_incoming_claim_sync();
  raise exception 'Tracking worker accessed incoming queue';
 exception when insufficient_privilege then null;end;
 begin
  perform public.erp_live_claim_submission(1,gen_random_uuid(),gen_random_uuid());
  raise exception 'Tracking worker accessed outgoing submission';
 exception when insufficient_privilege then null;end;
end $m17$;
reset role;
set local role m17_incoming_worker_candidate;
do $m17$
begin
 if erp_worker_candidate.erp_incoming_claim_sync() is not null then raise exception 'Locked incoming worker claimed a job';end if;
 begin
  perform erp_worker_candidate.erp_live_claim_next_tracking();
  raise exception 'Incoming worker accessed tracking queue';
 exception when insufficient_privilege then null;end;
 begin
  perform public.erp_record_supplier_payment(1,gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),100,current_date,'test');
  raise exception 'Incoming worker accessed financial write';
 exception when insufficient_privilege then null;end;
end $m17$;
reset role;
-- Only this disposable transaction may simulate release. Verify allowed
-- queue calls execute successfully even with no direct data grants.
create or replace function public.erp_live_submission_release_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $m17$select true$m17$;
create or replace function public.erp_live_credit_issue_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $m17$select true$m17$;
create or replace function public.erp_incoming_release_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $m17$select true$m17$;
set local role m17_tracking_worker_candidate;
do $m17$
begin
 if erp_worker_candidate.erp_live_claim_next_tracking() is not null
 or erp_worker_candidate.erp_live_claim_recovery() is not null
 or erp_worker_candidate.erp_claim_credit_check() is not null then raise exception 'Unexpected persisted queue work';end if;
end $m17$;
reset role;
set local role m17_incoming_worker_candidate;
do $m17$
begin
 if erp_worker_candidate.erp_incoming_claim_sync() is not null then raise exception 'Unexpected persisted incoming queue work';end if;
end $m17$;
reset role;
rollback;
do $m17$
begin
 if exists(select 1 from pg_roles where rolname in ('m17_tracking_worker_candidate','m17_incoming_worker_candidate')) or to_regnamespace('erp_worker_candidate') is not null then raise exception 'Worker candidate failed rollback';end if;
end $m17$;
select 'M17_WORKER_ROLE_ISOLATION_CANDIDATE_PASS' as result;
