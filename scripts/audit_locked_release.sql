-- M17 pre-release security baseline. Read-only; never enables live operations.
-- Run against the disposable migrated database and, with owner authorization,
-- the locked hosted candidate. Deliberately fails if any live gate is enabled.
do $audit$
declare failures text[];
begin
 if public.erp_live_submission_release_enabled() is distinct from false
 or public.erp_live_credit_draft_enabled() is distinct from false
 or public.erp_live_credit_issue_enabled() is distinct from false
 or public.erp_live_credit_posting_enabled() is distinct from false
 or public.erp_incoming_onboarding_enabled() is distinct from false
 or public.erp_incoming_release_enabled() is distinct from false
 or public.erp_incoming_accounting_enabled() is distinct from false then
  raise exception 'M17: live release gate open in locked candidate';
 end if;
 select array_agg(c.relname order by c.relname) into failures from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relkind in ('r','p') and not c.relrowsecurity;
 if failures is not null then raise exception 'M17: public tables without RLS: %',failures;end if;
 select array_agg(c.relname order by c.relname) into failures from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relkind='v' and not coalesce(c.reloptions @> array['security_invoker=true'],false)
 and (has_table_privilege('anon',c.oid,'select') or has_table_privilege('authenticated',c.oid,'select') or exists(select 1 from pg_attribute a where a.attrelid=c.oid and a.attnum>0 and not a.attisdropped and (has_column_privilege('anon',c.oid,a.attnum,'select') or has_column_privilege('authenticated',c.oid,a.attnum,'select'))));
 if failures is not null then raise exception 'M17: client-accessible non-invoker views: %',failures;end if;
 select array_agg(p.oid::regprocedure::text order by p.oid::regprocedure::text) into failures from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.prosecdef and (has_function_privilege('anon',p.oid,'execute') or has_function_privilege('authenticated',p.oid,'execute'));
 if failures is not null then raise exception 'M17: exposed privileged public functions: %',failures;end if;
 select array_agg(c.relname order by c.relname) into failures from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relname like 'erp_%' and c.relkind in ('r','p','v')
 and (has_table_privilege('anon',c.oid,'select,insert,update,delete,truncate,references,trigger') or exists(select 1 from pg_attribute a where a.attrelid=c.oid and a.attnum>0 and not a.attisdropped and has_column_privilege('anon',c.oid,a.attnum,'select,insert,update,references')));
 if failures is not null then raise exception 'M17: anonymous ERP table privileges: %',failures;end if;
 select array_agg(p.oid::regprocedure::text) into failures from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.proname like 'erp_%' and has_function_privilege('anon',p.oid,'execute');
 if failures is not null then raise exception 'M17: anonymous ERP RPC privileges: %',failures;end if;
 -- Profiles have their own authenticated RLS workflows. Credit postings have
 -- narrow tenant-scoped SELECT only for canonical accounting views.
 select array_agg(c.relname order by c.relname) into failures from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relkind in ('r','p') and c.relname ~ '^erp_(einvoice_|incoming_|wafeq_|live_independent|supplier_payment)'
 and c.relname not in ('erp_einvoice_company_profiles','erp_einvoice_customer_profiles')
 and (has_table_privilege('authenticated',c.oid,'insert,update,delete,truncate,references,trigger')
 or exists(select 1 from pg_attribute a where a.attrelid=c.oid and a.attnum>0 and not a.attisdropped
 and (has_column_privilege('authenticated',c.oid,a.attnum,'insert,update,references')
 or (has_column_privilege('authenticated',c.oid,a.attnum,'select') and not (c.relname='erp_einvoice_credit_postings' and a.attname in ('draft_id','company_id','invoice_id','project_id','credit_note_number','credit_date','net_fils','vat_fils','total_fils'))))));
 if failures is not null then raise exception 'M17: unexpected client access to private fiscal evidence: %',failures;end if;
 select array_agg(c.relname order by c.relname) into failures from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relkind in ('r','p') and c.relname ~ '^erp_(einvoice_live_|einvoice_credit_|incoming_|live_independent|supplier_payment)'
 and (has_table_privilege('service_role',c.oid,'insert,update,delete,truncate,trigger') or exists(select 1 from pg_attribute a where a.attrelid=c.oid and a.attnum>0 and not a.attisdropped and has_column_privilege('service_role',c.oid,a.attnum,'insert,update')));
 if failures is not null then raise exception 'M17: direct runtime write grants on locked fiscal tables: %',failures;end if;
 select array_agg(p.oid::regprocedure::text order by p.oid::regprocedure::text) into failures from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.proname ~ '^erp_(live_|incoming_|credit_|post_einvoice|post_incoming|review_incoming|record_supplier|reverse_supplier|prepare_live_credit|abandon_live_credit|finish_credit|claim_credit|record_credit|enqueue_credit|verify_credit_xml)'
 and (has_function_privilege('authenticated',p.oid,'execute') or has_function_privilege('anon',p.oid,'execute')
 or (p.oid<>to_regprocedure('public.erp_incoming_setup_status(integer,uuid)') and has_function_privilege('service_role',p.oid,'execute')));
 if failures is not null then raise exception 'M17: locked workflow RPC privileges: %',failures;end if;
 if not has_function_privilege('authenticated','public.erp_current_live_admin_session(integer)','execute')
 or has_function_privilege('service_role','public.erp_current_live_admin_session(integer)','execute')
 or has_function_privilege('anon','public.erp_current_live_admin_session(integer)','execute')
 or has_schema_privilege('authenticated','erp_private','usage')
 or has_table_privilege('authenticated','auth.sessions','select') then raise exception 'M17: invalid session-check privilege boundary';end if;
 -- Critical database-side controls must remain enabled after migrations.
 select array_agg(required.trigger_name order by required.trigger_name) into failures
 from (values
 ('erp_live_independent_reviews','erp_live_independent_review_immutable'),
 ('erp_einvoice_credit_reviews','credit_review_immutable'),
 ('erp_einvoice_live_submissions','erp_live_enforce_independent_gate'),
 ('erp_einvoice_live_submissions','erp_live_require_outgoing_grant'),
 ('erp_einvoice_live_submissions','erp_live_submission_guard'),
 ('erp_einvoice_live_submissions','live_enqueue_recovery'),
 ('erp_einvoice_credit_issuances','credit_issuance_guard'),
 ('erp_einvoice_credit_issuances','enqueue_credit_check')
 ) as required(table_name,trigger_name)
 where not exists(select 1 from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relname=required.table_name and t.tgname=required.trigger_name and not t.tgisinternal and t.tgenabled in ('O','A'));
 if failures is not null then raise exception 'M17: missing or disabled critical triggers: %',failures;end if;
 -- Retired registers are owner-only helpers of the session-bound read path.
 select array_agg(p.oid::regprocedure::text order by p.oid::regprocedure::text) into failures
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where n.nspname='public' and p.proname in ('erp_list_live_submission_status','erp_list_einvoice_credit_workspace','erp_list_incoming_workspace','erp_list_supplier_payables')
 and (has_function_privilege('anon',p.oid,'execute') or has_function_privilege('authenticated',p.oid,'execute') or has_function_privilege('service_role',p.oid,'execute'));
 if failures is not null then raise exception 'M17: obsolete actor-parameter register RPC remains executable: %',failures;end if;
 -- Migrated session-bound register is the only authenticated entry point.
 if to_regprocedure('public.erp_session_live_register(integer,text)') is null
 or to_regprocedure('erp_private.session_live_register(integer,text)') is null
 or not has_function_privilege('authenticated','public.erp_session_live_register(integer,text)','execute')
 or has_function_privilege('anon','public.erp_session_live_register(integer,text)','execute')
 or has_function_privilege('service_role','public.erp_session_live_register(integer,text)','execute')
 or not has_function_privilege('authenticated','erp_private.session_live_register(integer,text)','execute')
 or has_function_privilege('anon','erp_private.session_live_register(integer,text)','execute')
 or has_function_privilege('service_role','erp_private.session_live_register(integer,text)','execute')
 or has_schema_privilege('authenticated','erp_private','usage')
 or (select prosecdef from pg_proc where oid=to_regprocedure('public.erp_session_live_register(integer,text)'))
 or not (select prosecdef from pg_proc where oid=to_regprocedure('erp_private.session_live_register(integer,text)'))
 then raise exception 'M17: invalid migrated register ACL boundary';end if;
 -- The five deployed mutation paths must exist, but have zero runtime grants.
 select array_agg(f.signature order by f.signature) into failures
 from (values ('public.erp_session_supplier_payment(integer,uuid,uuid,bigint,date,text,boolean)',false),
('erp_private.session_supplier_payment(integer,uuid,uuid,bigint,date,text,boolean)',true),
('public.erp_session_supplier_reversal(integer,uuid,text,boolean)',false),
('erp_private.session_supplier_reversal(integer,uuid,text,boolean)',true),
('public.erp_session_incoming_review(integer,uuid,text,text,text,uuid,boolean)',false),
('erp_private.session_incoming_review(integer,uuid,text,text,text,uuid,boolean)',true),
('public.erp_session_incoming_vat(integer,uuid,text,bigint,text,boolean,boolean,boolean,boolean)',false),
('erp_private.session_incoming_vat(integer,uuid,text,bigint,text,boolean,boolean,boolean,boolean)',true),
('public.erp_session_incoming_expense(integer,uuid,text,text,text,jsonb,boolean)',false),
('erp_private.session_incoming_expense(integer,uuid,text,text,text,jsonb,boolean)',true)) as f(signature,private_definer)
 left join pg_proc p on p.oid=to_regprocedure(f.signature)
 where p.oid is null or p.prosecdef is distinct from f.private_definer
 or has_function_privilege('anon',p.oid,'execute')
 or has_function_privilege('authenticated',p.oid,'execute')
 or has_function_privilege('service_role',p.oid,'execute');
 if failures is not null then raise exception 'M17: staged accounting endpoint missing or unlocked: %',failures;end if;
 -- Outgoing review creation and worker capabilities remain fixture-only.
 if to_regprocedure('public.erp_session_outgoing_review(integer,uuid,text,uuid,text,text,text,boolean)') is not null
 or to_regprocedure('erp_private.session_outgoing_review(integer,uuid,text,uuid,text,text,text,boolean)') is not null
 or to_regnamespace('erp_worker_candidate') is not null
 or exists(select 1 from pg_roles where rolname in ('m17_tracking_worker_candidate','m17_incoming_worker_candidate'))
 then raise exception 'M17: temporary approval or worker candidate persisted';end if;
 if exists(select 1 from storage.buckets where public) then raise exception 'M17: public storage bucket in locked ERP';end if;
 -- M18: fail CI if the core deployed session, tenant and audit boundaries drift.
 if (select count(*) from pg_policies where permissive='RESTRICTIVE' and roles=array['authenticated']::name[] and
 (schemaname,tablename,policyname) in (
 ('public','erp_members','m18_member_live_session'),
 ('public','erp_company_access','m18_access_live_session'),
 ('storage','objects','m18_storage_live_session')))<>3
 then raise exception 'M18: missing restrictive session policy';end if;
 if not (select relrowsecurity from pg_class where oid='public.erp_audit_events'::regclass)
 or not has_table_privilege('authenticated','public.erp_audit_events','select')
 or has_table_privilege('authenticated','public.erp_audit_events','insert,update,delete,truncate')
 or has_any_column_privilege('authenticated','public.erp_audit_events','insert,update,references')
 or has_table_privilege('anon','public.erp_audit_events','select,insert,update,delete,truncate')
 or has_table_privilege('service_role','public.erp_audit_events','insert,update,delete,truncate')
 then raise exception 'M18: audit grant boundary changed';end if;
 if (select count(*) from pg_trigger where tgname='m18_capture_audit' and tgenabled in ('O','A') and not tgisinternal)<22
 then raise exception 'M18: audit triggers missing or disabled';end if;
 if has_table_privilege('authenticated','public.erp_company','insert,delete,truncate')
 or has_table_privilege('authenticated','public.erp_company_access','insert,update,delete,truncate')
 or has_any_column_privilege('authenticated','public.erp_company_access','insert,update,references')
 then raise exception 'M18: unauthorized company provisioning or access grant';end if;
 raise notice 'M18_DEPLOYED_SECURITY_BASELINE_PASS';
 raise notice 'M17_RELEASE_LOCK_SECURITY_BASELINE_PASS';
end $audit$;
select 'M17_RELEASE_LOCK_SECURITY_BASELINE_PASS' as result;