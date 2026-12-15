-- Owner/operator read-only check; no customer records or secrets returned.
-- Expected: zero exposure, three restrictive policies, 22+ audit triggers.
select jsonb_build_object(
 'unprotected_public_tables',(select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind in ('r','p') and not c.relrowsecurity),
 'non_invoker_public_views',(select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind='v' and not coalesce(c.reloptions @> array['security_invoker=true'],false)),
 'anonymous_erp_access',(select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname like 'erp_%' and c.relkind in ('r','p','v') and (has_table_privilege('anon',c.oid,'select,insert,update,delete,truncate,references,trigger') or has_any_column_privilege('anon',c.oid,'select,insert,update,references'))),
 'anonymous_erp_functions',(select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname like 'erp_%' and has_function_privilege('anon',p.oid,'execute')),
 'public_buckets',(select count(*) from storage.buckets where public),
 'session_policies',(select count(*) from pg_policies where permissive='RESTRICTIVE' and (schemaname,tablename,policyname) in (('public','erp_members','m18_member_live_session'),('public','erp_company_access','m18_access_live_session'),('storage','objects','m18_storage_live_session'))),
 'active_audit_triggers',(select count(*) from pg_trigger where tgname='m18_capture_audit' and tgenabled in ('O','A') and not tgisinternal),
 'client_audit_write',has_table_privilege('authenticated','public.erp_audit_events','insert,update,delete,truncate') or has_any_column_privilege('authenticated','public.erp_audit_events','insert,update'),
 'audit_events_last_24h',(select count(*) from public.erp_audit_events where occurred_at>=now()-interval '24 hours'),
 'access_changes_last_24h',(select count(*) from public.erp_audit_events where occurred_at>=now()-interval '24 hours' and entity in ('erp_company_access','erp_members')),
 'production_einvoice_enabled',(public.erp_live_submission_release_enabled() is distinct from false or public.erp_live_credit_draft_enabled() is distinct from false or public.erp_live_credit_issue_enabled() is distinct from false or public.erp_live_credit_posting_enabled() is distinct from false or public.erp_incoming_onboarding_enabled() is distinct from false or public.erp_incoming_release_enabled() is distinct from false or public.erp_incoming_accounting_enabled() is distinct from false)
) as security_health;
