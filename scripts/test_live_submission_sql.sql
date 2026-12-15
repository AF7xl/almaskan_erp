-- Disposable local CI database only. All fixtures and the temporary release
-- override roll back. Never run against the hosted project.
\set ON_ERROR_STOP on
begin;
do $$
begin
 if public.erp_live_submission_release_enabled() then raise exception 'Release unexpectedly enabled'; end if;
 begin
   perform public.erp_live_claim_submission(1,gen_random_uuid(),gen_random_uuid());
   raise exception 'Release lock bypassed';
 exception when insufficient_privilege then null;
 end;
end $$;
-- Simulate a future release exclusively within this isolated test transaction.
create or replace function public.erp_live_credit_draft_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $$select true$$;
create or replace function public.erp_live_credit_issue_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $$select true$$;
create or replace function public.erp_live_credit_posting_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $$select true$$;
create or replace function public.erp_live_submission_release_enabled()
returns boolean language sql stable security invoker set search_path=pg_catalog as $$select true$$;
-- Independent review recording candidate: fixture-only, no live permissions.
create function erp_private.session_outgoing_review(p_company integer,p_draft uuid,p_hash text,p_attempt uuid,p_buyer text,p_tax text,p_history text,p_confirmed boolean)
returns uuid language plpgsql security definer set search_path=pg_catalog as $m17$
declare actor uuid:=auth.uid(); result uuid; draft public.erp_einvoice_local_drafts%rowtype;
begin
 if p_confirmed is distinct from true or public.erp_current_live_admin_session(p_company) is distinct from true or public.erp_live_submission_release_enabled() is distinct from true
 then raise exception 'Authorized independent review required' using errcode='42501';end if;
 select * into draft from public.erp_einvoice_local_drafts where id=p_draft and company_id=p_company and content_sha256=p_hash for update;
 if not found or draft.prepared_by=actor or not exists(select 1 from public.erp_einvoice_local_reviews r where r.draft_id=p_draft and r.evidence_sha256=p_hash and not r.send_enabled and r.reviewed_by<>actor)
 or not exists(select 1 from public.erp_invoices i where i.id=draft.invoice_id and i.company_id=p_company and i.version=draft.source_version and i.status='issued')
 or not exists(select 1 from public.erp_wafeq_live_connections g where g.company_id=p_company and g.attempt_id=p_attempt and g.status='authorized' and g.requested_mode='outgoing')
 then raise exception 'Current independent evidence required' using errcode='42501';end if;
 if coalesce(length(btrim(p_buyer)),0) not between 8 and 250 or coalesce(length(btrim(p_tax)),0) not between 8 and 250 or coalesce(length(btrim(p_history)),0) not between 8 and 250
 then raise exception 'Review references required' using errcode='22023';end if;
 select id into result from public.erp_live_independent_reviews where company_id=p_company and draft_id=p_draft and evidence_sha256=p_hash and grant_attempt=p_attempt and reviewed_by=actor and buyer_identity_ref=btrim(p_buyer) and tax_scope_ref=btrim(p_tax) and external_history_ref=btrim(p_history) and expires_at>clock_timestamp() order by reviewed_at desc limit 1;
 if found then return result;end if;
 insert into public.erp_live_independent_reviews(company_id,draft_id,evidence_sha256,grant_attempt,reviewed_by,buyer_identity_ref,tax_scope_ref,external_history_ref,expires_at)
 values(p_company,p_draft,p_hash,p_attempt,actor,btrim(p_buyer),btrim(p_tax),btrim(p_history),clock_timestamp()+interval '1 day') returning id into result;
 return result;
end $m17$;
revoke all on function erp_private.session_outgoing_review(integer,uuid,text,uuid,text,text,text,boolean) from public,anon,authenticated,service_role;
grant execute on function erp_private.session_outgoing_review(integer,uuid,text,uuid,text,text,text,boolean) to authenticated;
create function public.erp_session_outgoing_review(p_company integer,p_draft uuid,p_hash text,p_attempt uuid,p_buyer text,p_tax text,p_history text,p_confirmed boolean)
returns uuid language sql security invoker set search_path=pg_catalog
return erp_private.session_outgoing_review(p_company,p_draft,p_hash,p_attempt,p_buyer,p_tax,p_history,p_confirmed);
revoke all on function public.erp_session_outgoing_review(integer,uuid,text,uuid,text,text,text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.erp_session_outgoing_review(integer,uuid,text,uuid,text,text,text,boolean) to authenticated;
do $$
declare
 original public.erp_einvoice_local_drafts%rowtype;
 d public.erp_einvoice_local_drafts%rowtype;
 i public.erp_invoices%rowtype;
 v uuid; other_v uuid; mismatch_v uuid; stale_v uuid; rid uuid; attempt uuid:=gen_random_uuid();
 reviewer uuid; independent_reviewer uuid; foreign_reviewer uuid; actor_claims jsonb; review_id uuid;
 body text; fingerprint text; response jsonb; ev jsonb; claimed jsonb;
 leased jsonb; token uuid; replacement_token uuid; observation jsonb; outcome jsonb;
 credit_request uuid:=gen_random_uuid(); credit_first jsonb; credit_second jsonb; credit_amount jsonb; credit_number jsonb; credit_payload text; credit_response jsonb; credit_doc jsonb; credit_hash text; credit_id uuid; credit_xml text; credit_xml_sha text; credit_observation uuid;
begin
 -- Use only the synthetic invoice already provisioned by local_erp_test.py.
 select x.* into strict original from public.erp_einvoice_local_drafts x join public.erp_einvoice_local_reviews r on r.draft_id=x.id where x.company_id=1;
 select * into strict i from public.erp_invoices where subject='CI production gate first stage' and company_id=1 and status='issued';
 select id into strict independent_reviewer from auth.users where email like 'ci-independent-%@example.com';
 select id into strict foreign_reviewer from auth.users where email like 'ci-b-%@example.com';
 select reviewed_by into strict reviewer from public.erp_einvoice_local_reviews where draft_id=original.id;
 body:=jsonb_build_object('source_id',i.id::text,'invoice_number',i.invoice_number,'currency','AED','issue_date',(i.issued_at at time zone 'Asia/Dubai')::date::text,'due_date',((i.issued_at at time zone 'Asia/Dubai')::date+30)::text,'customer',jsonb_build_object('id','0235:1990000002','vat_number','199000000200003','name','Synthetic buyer'),'line_items',jsonb_build_array(jsonb_build_object('description','Fictional service','quantity',1,'unit_code','E48','unit_price',i.net_fils::numeric/100,'tax_category','S','tax_percent',5)))::text;
 fingerprint:=encode(sha256(convert_to(body,'UTF8')),'hex');
 ev:=jsonb_build_object('draft_status','draft_prepared','send_enabled',false,'draft',body::jsonb,'net_fils',i.net_fils,'vat_fils',i.vat_fils,'total_fils',i.total_fils,'history_mode','linked','prior_credit_count',0,'prior_net_fils',i.prior_net_fils,'supply_date',i.supply_date::text,'confirmed_stage','advance','seller_snapshot',jsonb_build_object('name','Synthetic seller','trn','199000000100003','address','Synthetic seller address'),'buyer_snapshot',jsonb_build_object('name','Synthetic buyer','trn','199000000200003','address','Synthetic buyer address'));
 insert into public.erp_einvoice_local_drafts(company_id,invoice_id,source_version,content_sha256,evidence,prepared_by)
 values(1,i.id,i.version,encode(sha256(convert_to(ev::text,'UTF8')),'hex'),ev,reviewer) returning * into d;
 insert into public.erp_einvoice_local_reviews(draft_id,reviewed_by,evidence_sha256) values(d.id,reviewer,d.content_sha256);
 insert into public.erp_wafeq_live_connections(company_id,attempt_id,initiator,expected_tin,external_id,status,expires_at,taxpayer_id,grant_id,tin,requested_mode,approved_scopes)
 values(1,attempt,reviewer,'1990000001','almaskan-live-ci-'||attempt,'authorized',now()+interval '10 minutes','txpay_ci_fixture','tgr_ci_fixture','1990000001','outgoing',array['invoices:read','invoices:write','taxpayer:read']);
 if public.erp_live_independent_gate(1,reviewer,d.id,d.content_sha256,fingerprint,attempt) then raise exception 'Missing independent review accepted'; end if;
 insert into public.erp_live_independent_reviews(company_id,draft_id,evidence_sha256,grant_attempt,reviewed_by,buyer_identity_ref,tax_scope_ref,external_history_ref,expires_at)
 values(1,d.id,d.content_sha256,attempt,reviewer,'CI buyer only','CI tax only','CI history only',clock_timestamp()+interval '1 day'),
 (1,d.id,d.content_sha256,attempt,foreign_reviewer,'CI buyer only','CI tax only','CI history only',clock_timestamp()+interval '1 day');
 if public.erp_live_independent_gate(1,reviewer,d.id,d.content_sha256,fingerprint,attempt) then raise exception 'Self or foreign review accepted'; end if;
 select jsonb_build_object('sub',reviewer,'session_id',s.id,'role','authenticated','is_anonymous',false) into strict actor_claims from auth.sessions s where s.user_id=reviewer order by s.created_at desc limit 1;
 perform set_config('request.jwt.claims',actor_claims::text,true);
 execute 'set local role authenticated';
 begin
  perform public.erp_session_outgoing_review(1,d.id,d.content_sha256,attempt,'CI buyer evidence','CI tax evidence','CI history evidence',true);
  raise exception 'Self approval recording accepted';
 exception when insufficient_privilege then null;end;
 execute 'reset role';
 select jsonb_build_object('sub',independent_reviewer,'session_id',s.id,'role','authenticated','is_anonymous',false) into strict actor_claims from auth.sessions s where s.user_id=independent_reviewer order by s.created_at desc limit 1;
 perform set_config('request.jwt.claims',actor_claims::text,true);
 execute 'set local role authenticated';
 begin
  perform public.erp_session_outgoing_review(1,d.id,repeat('0',64),attempt,'CI buyer evidence','CI tax evidence','CI history evidence',true);
  raise exception 'Incorrect evidence approved';
 exception when insufficient_privilege then null;end;
 begin
  perform public.erp_session_outgoing_review(2,d.id,d.content_sha256,attempt,'CI buyer evidence','CI tax evidence','CI history evidence',true);
  raise exception 'Foreign approval accepted';
 exception when insufficient_privilege then null;end;
 begin
  perform public.erp_session_outgoing_review(1,d.id,d.content_sha256,attempt,'CI buyer evidence','CI tax evidence','CI history evidence',false);
  raise exception 'Unconfirmed review accepted';
 exception when insufficient_privilege then null;end;
 review_id:=public.erp_session_outgoing_review(1,d.id,d.content_sha256,attempt,'CI buyer evidence','CI tax evidence','CI history evidence',true);
 if review_id is null or public.erp_session_outgoing_review(1,d.id,d.content_sha256,attempt,'CI buyer evidence','CI tax evidence','CI history evidence',true) is distinct from review_id then raise exception 'Review retry duplicated';end if;
 execute 'reset role';
 perform set_config('request.jwt.claims','{}',true);
 if not exists(select 1 from public.erp_live_independent_reviews where id=review_id and reviewed_by=independent_reviewer and company_id=1) then raise exception 'Incorrect independent review actor';end if;
 raise notice 'M17_SESSION_BOUND_INDEPENDENT_REVIEW_CANDIDATE_PASS';
 if not public.erp_live_independent_gate(1,reviewer,d.id,d.content_sha256,fingerprint,attempt) or public.erp_live_independent_gate(1,reviewer,d.id,d.content_sha256,repeat('0',64),attempt) then raise exception 'Independent gate not bound to exact evidence'; end if;
 -- The second reviewer must still be authorized when approval is used.
 update public.erp_members set active=false where user_id=independent_reviewer;
 if public.erp_live_independent_gate(1,reviewer,d.id,d.content_sha256,fingerprint,attempt) then raise exception 'Disabled independent reviewer accepted'; end if;
 update public.erp_members set active=true where user_id=independent_reviewer;
 if not public.erp_live_independent_gate(1,reviewer,d.id,d.content_sha256,fingerprint,attempt) then raise exception 'Restored reviewer unexpectedly rejected'; end if;
 -- Immutable evidence must not be rewritten or erased even by the fixture owner.
 begin
   update public.erp_live_independent_reviews set buyer_identity_ref='CI altered evidence' where draft_id=d.id and reviewed_by=independent_reviewer;
   raise exception 'Independent review evidence altered';
 exception when invalid_parameter_value then null;
 end;
 begin
   delete from public.erp_live_independent_reviews where draft_id=d.id and reviewed_by=independent_reviewer;
   raise exception 'Independent review evidence deleted';
 exception when invalid_parameter_value then null;
 end;
 if not public.erp_live_independent_gate(1,reviewer,d.id,d.content_sha256,fingerprint,attempt) then raise exception 'Independent review changed after denied tampering'; end if;
 raise notice 'M17_INDEPENDENT_REVIEW_REVOCATION_IMMUTABILITY_PASS';
 raise notice 'EINVOICE_INDEPENDENT_REVIEW_GATE_PASS';
 response:=jsonb_build_object('valid',true,'invoice_type_code','380','route','delivery','invoice_id',i.invoice_number,'effective_recipient_id','0235:1990000002','errors','[]'::jsonb,'warnings','[]'::jsonb);
 -- Reject provider checks with warnings or unconfirmed routes.
 begin
   insert into public.erp_einvoice_live_validations(company_id,draft_id,connection_attempt_id,grant_id,taxpayer_id,payload,payload_sha256,response)
   values(1,d.id,attempt,'tgr_ci_fixture','txpay_ci_fixture',body,fingerprint,response||'{"route":"unconfirmed"}'::jsonb);
   raise exception 'Unconfirmed route accepted';
 exception when check_violation then null;
 end;
 insert into public.erp_einvoice_live_validations(company_id,draft_id,connection_attempt_id,grant_id,taxpayer_id,payload,payload_sha256,response,validated_at)
 values(1,d.id,attempt,'tgr_ci_fixture','txpay_ci_fixture',body,fingerprint,response,now()-interval '2 minutes') returning id into v;
 begin
   perform public.erp_live_reserve_validated_invoice(1,v,reviewer);
   raise exception 'Missing approval accepted';
 exception when invalid_parameter_value then null;
 end;
 insert into public.erp_einvoice_live_approvals(validation_id,approved_by,approved_at) values(v,reviewer,now()-interval '1 minute');
 insert into public.erp_einvoice_live_validations(company_id,draft_id,connection_attempt_id,grant_id,taxpayer_id,payload,payload_sha256,response,validated_at)
 values(1,d.id,attempt,'tgr_ci_fixture','txpay_ci_fixture',body,fingerprint,response||'{"effective_recipient_id":"0235:1990000003"}'::jsonb,now()-interval '2 minutes') returning id into mismatch_v;
 insert into public.erp_einvoice_live_approvals(validation_id,approved_by,approved_at) values(mismatch_v,reviewer,now()-interval '1 minute');
 begin
   perform public.erp_live_reserve_validated_invoice(1,mismatch_v,reviewer);
   raise exception 'Recipient mismatch accepted';
 exception when invalid_parameter_value then null;
 end;
 insert into public.erp_einvoice_live_validations(company_id,draft_id,connection_attempt_id,grant_id,taxpayer_id,payload,payload_sha256,response,validated_at)
 values(1,d.id,attempt,'tgr_ci_fixture','txpay_ci_fixture',body,fingerprint,response,now()-interval '20 minutes') returning id into stale_v;
 insert into public.erp_einvoice_live_approvals(validation_id,approved_by,approved_at) values(stale_v,reviewer,now()-interval '19 minutes');
 begin
   perform public.erp_live_reserve_validated_invoice(1,stale_v,reviewer);
   raise exception 'Stale validation accepted';
 exception when invalid_parameter_value then null;
 end;
 begin
   perform public.erp_live_reserve_validated_invoice(2,v,reviewer);
   raise exception 'Foreign company reservation accepted';
 exception when invalid_parameter_value then null;
 end;
 update public.erp_wafeq_live_connections set requested_mode='read_only',approved_scopes=array['invoices:read','taxpayer:read'] where company_id=1;
 begin
   perform public.erp_live_reserve_validated_invoice(1,v,reviewer);
   raise exception 'Read-only grant reserved a live transmission';
 exception when insufficient_privilege then null;
 end;
 update public.erp_wafeq_live_connections set requested_mode='outgoing',approved_scopes=array['invoices:read','invoices:write','taxpayer:read'] where company_id=1;
 outcome:=public.erp_live_load_workflow_record(1,reviewer,'draft',d.id);
 if outcome->>'payload' is distinct from body or outcome->>'payload_sha256' is distinct from fingerprint then raise exception 'Workflow draft bytes not preserved'; end if;
 v:=public.erp_live_store_validation(1,d.id,reviewer,body,fingerprint,response||'{"profile_execution_id":"00000000"}'::jsonb,attempt,'txpay_ci_fixture','tgr_ci_fixture');
 begin
   perform public.erp_live_confirm_and_reserve(1,v,reviewer,repeat('0',64));
   raise exception 'Wrong confirmation fingerprint accepted';
 exception when invalid_parameter_value then null;
 end;
 if exists(select 1 from public.erp_einvoice_live_approvals where validation_id=v) then raise exception 'Invalid confirmation created approval'; end if;
 outcome:=public.erp_live_load_workflow_record(1,reviewer,'validation',v);
 if outcome->>'payload_sha256' is distinct from fingerprint then raise exception 'Workflow validation unavailable'; end if;
 rid:=public.erp_live_confirm_and_reserve(1,v,reviewer,fingerprint);
 if rid is null or public.erp_live_confirm_and_reserve(1,v,reviewer,fingerprint) is distinct from rid then raise exception 'Confirmation not idempotent'; end if;
 if (select count(*) from public.erp_einvoice_live_approvals where validation_id=v)<>1 then raise exception 'Approval not recorded exactly once'; end if;
 perform set_config('request.jwt.claim.sub',reviewer::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',reviewer::text,'role','authenticated')::text,true);
 begin
   insert into public.erp_invoice_credits(company_id,invoice_id,reason) values(1,i.id,'Synthetic attempted local credit after live reservation');
   raise exception 'Local correction bypassed production journal';
 exception when insufficient_privilege then
   if sqlerrm not like 'Electronic billing history locked%' then raise; end if;
 end;
 raise notice 'EINVOICE_LOCAL_CORRECTION_LOCK_PASS';
 if not exists(select 1 from public.erp_einvoice_live_submissions s where s.id=rid and s.validated_at<=s.approved_at and s.approved_at<=s.reserved_at and s.reserved_at<=s.updated_at) then raise exception 'Reservation timestamp sequence invalid'; end if;
 outcome:=public.erp_live_load_workflow_record(1,reviewer,'submission',rid);
 if outcome->>'id' is distinct from rid::text or outcome->>'payload' is distinct from body then raise exception 'Workflow reservation unavailable'; end if;
 raise notice 'EINVOICE_LIVE_CONFIRMATION_TRANSACTION_PASS';
 insert into public.erp_einvoice_live_validations(company_id,draft_id,connection_attempt_id,grant_id,taxpayer_id,payload,payload_sha256,response,validated_at)
 values(1,d.id,attempt,'tgr_ci_fixture','txpay_ci_fixture',body,fingerprint,response,now()-interval '2 minutes') returning id into other_v;
 insert into public.erp_einvoice_live_approvals(validation_id,approved_by,approved_at) values(other_v,reviewer,now()-interval '1 minute');
 begin
   perform public.erp_live_reserve_validated_invoice(1,other_v,reviewer);
   raise exception 'Second original reservation accepted';
 exception when invalid_parameter_value then null;
 end;
 claimed:=public.erp_live_claim_submission(1,rid,reviewer);
 if claimed->>'status' is distinct from 'submitting' or claimed->>'payload' is distinct from body or claimed->>'idempotency_key' is distinct from 'erp-live-'||i.id::text||'-'||fingerprint then raise exception 'Claim does not preserve approved bytes'; end if;
 if public.erp_live_claim_submission(1,rid,reviewer) is not null then raise exception 'Second claim accepted'; end if;
 if not public.erp_live_finish_submission(1,rid,'submitting','uncertain') then raise exception 'Uncertain outcome not saved'; end if;
 if public.erp_live_claim_submission(1,rid,reviewer) is not null then raise exception 'Uncertain outcome was resubmittable'; end if;
 if public.erp_live_finish_submission(1,rid,'submitting','accepted','inv_ci_fixture','queued') then raise exception 'Stale transition accepted'; end if;
 update public.erp_einvoice_live_recovery_jobs set next_check_at=clock_timestamp()-interval '1 second' where submission_id=rid;
 leased:=public.erp_live_claim_recovery();token:=(leased->>'lease_token')::uuid;
 if token is null or leased->>'submission_id' is distinct from rid::text or leased ? 'payload' or not public.erp_live_recovery_lease_active(1,rid,token) or public.erp_live_recovery_lease_active(2,rid,token) or public.erp_live_claim_recovery() is not null then raise exception 'Recovery lease invalid'; end if;
 observation:=jsonb_build_object('document_id','inv_ci_fixture','source_id',i.id::text,'invoice_number',i.invoice_number,'currency','AED','total',(i.total_fils::numeric/100)::numeric(14,2)::text,'invoice_type_code','380','recipient_id','0235:1990000002');
 outcome:=public.erp_live_finish_recovery(1,rid,token,202,'{"document_id":"inv_ci_fixture","status":"queued"}'::jsonb,200,observation||'{"source_id":"wrong"}'::jsonb);
 if outcome->>'status' is distinct from 'unconfirmed' or (select status from public.erp_einvoice_live_submissions where id=rid)<>'uncertain' then raise exception 'Mismatched recovery accepted'; end if;
 update public.erp_einvoice_live_recovery_jobs set next_check_at=clock_timestamp()-interval '1 second' where submission_id=rid;
 leased:=public.erp_live_claim_recovery();token:=(leased->>'lease_token')::uuid;
 outcome:=public.erp_live_finish_recovery(1,rid,token,202,'{"document_id":"inv_ci_fixture","status":"queued"}'::jsonb,200,observation);
 if outcome->>'status' is distinct from 'accepted' then raise exception 'Receipt recovery not persisted'; end if;
 raise notice 'EINVOICE_AUTOMATIC_RECEIPT_RECOVERY_SQL_PASS';
 begin
   update public.erp_einvoice_live_submissions set idempotency_key='changed' where id=rid;
   raise exception 'Immutable reservation changed';
 exception when invalid_parameter_value or check_violation then null;
 end;
 if (select count(*) from public.erp_einvoice_live_submissions where company_id=1 and invoice_id=i.id)<>1 then raise exception 'Original uniqueness failed'; end if;
 -- Tracking queue is automatically created on accepted receipt.
 leased:=public.erp_live_claim_next_tracking();
 token:=(leased->>'lease_token')::uuid;
 if token is null or leased->>'submission_id' is distinct from rid::text or leased ? 'payload' or not public.erp_live_tracking_lease_active(1,rid,token) or public.erp_live_tracking_lease_active(2,rid,token) or public.erp_live_claim_tracking(1) is not null or public.erp_live_claim_tracking(2) is not null then raise exception 'Tracking lease isolation failed'; end if;
 observation:=jsonb_build_object('document_id','inv_ci_fixture','source_id',i.id::text,'invoice_number',i.invoice_number,'currency','AED','total',(i.total_fils::numeric/100)::numeric(14,2)::text,'invoice_type_code','380','recipient_id','0235:1990000002','delivery_status','delivered_confirmed','tdd_status','reported');
 outcome:=public.erp_live_finish_tracking(1,rid,gen_random_uuid(),200,observation);
 if outcome->>'status' is distinct from 'lease_lost' then raise exception 'Wrong lease accepted'; end if;
 outcome:=public.erp_live_finish_tracking(1,rid,token,200,observation);
 if outcome->>'status' is distinct from 'observed' or outcome->>'delay_seconds' is distinct from '86400' then raise exception 'Valid observation rejected: %',outcome; end if;
 -- Milestone 15: local planning only. No financial ledger entries.
 credit_amount:=public.erp_credit_amounts(20,1,0,0,10);
 if credit_amount->>'vat_fils' is distinct from '1' or public.erp_credit_amounts(20,1,10,1,10)->>'vat_fils' is distinct from '0' then raise exception 'Cumulative VAT rounding mismatch'; end if;
 credit_first:=public.erp_prepare_live_credit_draft(1,reviewer,rid,credit_request,100000,'Synthetic agreed reduction');
 if credit_first->>'net_fils' is distinct from '100000' or credit_first->>'vat_fils' is distinct from '5000' or credit_first->>'total_fils' is distinct from '105000' or credit_first->>'send_enabled' is distinct from 'false' or credit_first->>'financial_posted' is distinct from 'false' then raise exception 'Partial credit plan incorrect: %',credit_first; end if;
 if public.erp_prepare_live_credit_draft(1,reviewer,rid,credit_request,100000,'Synthetic agreed reduction') is distinct from credit_first then raise exception 'Credit request not idempotent'; end if;
 begin
   perform public.erp_prepare_live_credit_draft(1,reviewer,rid,credit_request,100001,'Synthetic agreed reduction');
   raise exception 'Changed credit request accepted';
 exception when invalid_parameter_value then null;
 end;
 begin
   perform public.erp_prepare_live_credit_draft(1,reviewer,rid,gen_random_uuid(),200001,'Synthetic excessive credit');
   raise exception 'Excessive credit accepted';
 exception when invalid_parameter_value then null;
 end;
 begin
   perform public.erp_prepare_live_credit_draft(2,foreign_reviewer,rid,gen_random_uuid(),100,'Synthetic foreign credit');
   raise exception 'Foreign credit accepted';
 exception when invalid_parameter_value then null;
 end;
 credit_second:=public.erp_prepare_live_credit_draft(1,reviewer,rid,gen_random_uuid(),200000,'Synthetic remaining credit');
 if credit_second->>'remaining_net_fils' is distinct from '0' or credit_second->>'remaining_vat_fils' is distinct from '0' or credit_second->>'vat_fils' is distinct from '10000' then raise exception 'Full remaining credit incorrect'; end if;
 begin
   perform public.erp_prepare_live_credit_draft(1,reviewer,rid,gen_random_uuid(),1,'Synthetic duplicate full credit');
   raise exception 'Over-credit after full planned reversal accepted';
 exception when invalid_parameter_value then null;
 end;
 begin
   update public.erp_einvoice_credit_drafts set reason='Changed evidence' where id=(credit_first->>'id')::uuid;
   raise exception 'Credit draft mutated';
 exception when invalid_parameter_value then null;
 end;
 if (select count(*) from public.erp_einvoice_credit_drafts where original_submission_id=rid)<>2 or exists(select 1 from public.erp_invoice_credits where invoice_id=i.id) then raise exception 'Credit planning affected accounting or duplicate prevention'; end if;
 begin
   perform public.erp_abandon_live_credit_draft(1,reviewer,(credit_first->>'id')::uuid,'Synthetic discard reason');
   raise exception 'Out of order abandonment accepted';
 exception when invalid_parameter_value then null;
 end;
 outcome:=public.erp_abandon_live_credit_draft(1,reviewer,(credit_second->>'id')::uuid,'Synthetic discard reason');
 if outcome->>'status' is distinct from 'abandoned' then raise exception 'Abandonment failed'; end if;
 if public.erp_abandon_live_credit_draft(1,reviewer,(credit_second->>'id')::uuid,'Synthetic discard reason') is distinct from outcome then raise exception 'Abandonment not idempotent'; end if;
 credit_second:=public.erp_prepare_live_credit_draft(1,reviewer,rid,gen_random_uuid(),200000,'Synthetic replacement plan');
 if credit_second->>'remaining_net_fils' is distinct from '0' or credit_second->>'remaining_vat_fils' is distinct from '0' then raise exception 'Abandonment did not restore capacity'; end if;
 outcome:=public.erp_list_einvoice_credit_workspace(1,reviewer);
 if jsonb_array_length(outcome->'originals')<>1 or jsonb_array_length(outcome->'plans')<>3 or outcome#>>'{originals,0,available_net_fils}' is distinct from '0' then raise exception 'Workspace amounts mismatch'; end if;
 begin
   perform public.erp_list_einvoice_credit_workspace(2,reviewer);
   raise exception 'Cross-company credit workspace accepted';
 exception when insufficient_privilege then null;
 end;
 raise notice 'EINVOICE_CREDIT_PLANNING_SQL_PASS';
 credit_id:=(credit_first->>'id')::uuid;
 begin
   perform public.erp_credit_reserve_number(1,reviewer,credit_id);
   raise exception 'Unreviewed credit numbered';
 exception when insufficient_privilege then null;
 end;
 insert into public.erp_einvoice_credit_reviews(draft_id,reviewed_by,reason_code,evidence_reference,expires_at) values(credit_id,independent_reviewer,'DL8.61.1.C','CI correction evidence',clock_timestamp()+interval '1 day');
 credit_number:=public.erp_credit_reserve_number(1,reviewer,credit_id);
 outcome:=public.erp_credit_load_candidate(1,reviewer,credit_id);
 if outcome#>>'{plan,id}' is distinct from credit_id::text or outcome#>>'{original,id}' is distinct from rid::text or outcome#>>'{review,credit_note_number}' is distinct from credit_number->>'credit_note_number' or public.erp_credit_load_candidate(2,reviewer,credit_id) is not null then raise exception 'Credit loader scope mismatch';end if;
 if credit_number->>'status' is distinct from 'number_reserved' or credit_number is distinct from public.erp_credit_reserve_number(1,reviewer,credit_id) then raise exception 'Credit numbering not idempotent'; end if;
 credit_payload:=jsonb_build_object('credit_note_number',credit_number->>'credit_note_number','issue_date',credit_number->>'issue_date','source_id',credit_id::text,'currency','AED','previous_invoice_source','ap','previous_document_id','inv_ci_fixture','credit_note_reason_code','DL8.61.1.C','customer',body::jsonb->'customer','line_items',jsonb_build_array(jsonb_build_object('description',credit_first->>'reason','quantity',1,'unit_code','E48','unit_price',1000,'tax_category','S','tax_percent',5)))::text;
 credit_response:=jsonb_build_object('valid',true,'invoice_id',credit_number->>'credit_note_number','invoice_type_code','381','profile_execution_id','00000000','effective_recipient_id','0235:1990000002','route','delivery','errors','[]'::jsonb,'warnings','[]'::jsonb);
 begin
   perform public.erp_credit_store_validation(1,reviewer,credit_id,credit_payload,credit_response||'{"invoice_type_code":"380"}'::jsonb);
   raise exception 'Incorrect credit type validated';
 exception when invalid_parameter_value then null;
 end;
 outcome:=public.erp_credit_store_validation(1,reviewer,credit_id,credit_payload,credit_response);
 credit_hash:=outcome->>'payload_sha256';
 if public.erp_credit_claim(1,reviewer,credit_id,repeat('0',64)) is not null then raise exception 'Wrong credit approval accepted'; end if;
 outcome:=public.erp_credit_claim(1,reviewer,credit_id,credit_hash);
 if outcome->>'status' is distinct from 'submitting' or outcome->>'idempotency_key' is distinct from 'erp-credit-'||credit_id::text||'-'||credit_hash or public.erp_credit_claim(1,reviewer,credit_id,credit_hash) is not null then raise exception 'Credit claim not atomic'; end if;
 if not public.erp_credit_mark_uncertain(1,credit_id) then raise exception 'Credit uncertainty not saved'; end if;
 credit_doc:=jsonb_build_object('document_id','inv_credit_ci','source_id',credit_id::text,'invoice_number',credit_number->>'credit_note_number','invoice_type_code','381','previous_document_id','inv_ci_fixture','currency','AED','recipient_id','0235:1990000002','total','1050.00','delivery_status','delivered_confirmed','tdd_status','reported');
 if public.erp_credit_record_observation(1,credit_id,202,'{"document_id":"inv_credit_ci","status":"queued"}',credit_doc||'{"total":"1050.01"}'::jsonb) is not null then raise exception 'Mismatched credit observation accepted'; end if;
 update public.erp_einvoice_credit_check_jobs set next_check_at=clock_timestamp()-interval '1 second' where draft_id=credit_id;
 leased:=public.erp_claim_credit_check();token:=(leased->>'lease_token')::uuid;
 if token is null or leased->>'draft_id' is distinct from credit_id::text or leased ? 'payload' or public.erp_claim_credit_check() is not null or not public.erp_credit_check_active(1,credit_id,token) then raise exception 'Credit recovery lease invalid';end if;
 if public.erp_finish_credit_check(1,credit_id,gen_random_uuid(),202,'{"document_id":"inv_credit_ci","status":"queued"}',200,credit_doc)->>'status' is distinct from 'lease_lost' then raise exception 'Wrong credit lease accepted';end if;
 outcome:=public.erp_finish_credit_check(1,credit_id,token,202,'{"document_id":"inv_credit_ci","status":"queued"}',200,credit_doc);
 if outcome->>'status' is distinct from 'observed' or outcome->>'reporting_status' is distinct from 'reported' or outcome->>'delay_seconds' is distinct from '86400' then raise exception 'Credit recovery failed: %',outcome; end if;
 raise notice 'EINVOICE_CREDIT_ISSUANCE_RECOVERY_SQL_PASS';
 if (select effective_total_fils from public.erp_invoice_balances where id=i.id)<>315000 then raise exception 'Unposted credit changed invoice balance'; end if;
 begin
   perform public.erp_post_einvoice_credit(1,reviewer,credit_id,gen_random_uuid());
   raise exception 'Unknown credit observation posted';
 exception when invalid_parameter_value then null;
 end;
 credit_observation:=(select id from public.erp_einvoice_credit_observations where draft_id=credit_id order by observed_at desc,id desc limit 1);
 begin
   perform public.erp_post_einvoice_credit(1,reviewer,credit_id,credit_observation);
   raise exception 'Unreconciled XML credit posted';
 exception when invalid_parameter_value then null;
 end;
 credit_xml:=format($xml$<CreditNote xmlns="urn:oasis:names:specification:ubl:schema:xsd:CreditNote-2" xmlns:cbc="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2" xmlns:cac="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2">
 <cbc:ID>%s</cbc:ID><cbc:IssueDate>%s</cbc:IssueDate><cbc:CreditNoteTypeCode>381</cbc:CreditNoteTypeCode><cbc:DocumentCurrencyCode>AED</cbc:DocumentCurrencyCode>
 <cac:DiscrepancyResponse><cbc:ResponseCode>DL8.61.1.C</cbc:ResponseCode></cac:DiscrepancyResponse>
 <cac:BillingReference><cac:InvoiceDocumentReference><cbc:ID>%s</cbc:ID><cbc:IssueDate>%s</cbc:IssueDate></cac:InvoiceDocumentReference></cac:BillingReference>
 <cac:AccountingSupplierParty><cac:Party><cbc:EndpointID schemeID="0235">1990000001</cbc:EndpointID><cac:PartyTaxScheme><cbc:CompanyID>199000000100003</cbc:CompanyID><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:PartyTaxScheme><cac:PartyLegalEntity><cbc:RegistrationName>Synthetic seller</cbc:RegistrationName></cac:PartyLegalEntity></cac:Party></cac:AccountingSupplierParty>
 <cac:AccountingCustomerParty><cac:Party><cbc:EndpointID schemeID="0235">1990000002</cbc:EndpointID><cac:PartyTaxScheme><cbc:CompanyID>199000000200003</cbc:CompanyID><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:PartyTaxScheme><cac:PartyLegalEntity><cbc:RegistrationName>Synthetic buyer</cbc:RegistrationName></cac:PartyLegalEntity></cac:Party></cac:AccountingCustomerParty>
 <cac:TaxTotal><cbc:TaxAmount currencyID="AED">50.00</cbc:TaxAmount><cac:TaxSubtotal><cbc:TaxableAmount currencyID="AED">1000.00</cbc:TaxableAmount><cbc:TaxAmount currencyID="AED">50.00</cbc:TaxAmount><cac:TaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>5</cbc:Percent><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:TaxCategory></cac:TaxSubtotal></cac:TaxTotal>
 <cac:LegalMonetaryTotal><cbc:TaxExclusiveAmount currencyID="AED">1000.00</cbc:TaxExclusiveAmount><cbc:TaxInclusiveAmount currencyID="AED">1050.00</cbc:TaxInclusiveAmount><cbc:PayableAmount currencyID="AED">1050.00</cbc:PayableAmount></cac:LegalMonetaryTotal>
 <cac:CreditNoteLine><cbc:CreditedQuantity unitCode="E48">1</cbc:CreditedQuantity><cbc:LineExtensionAmount currencyID="AED">1000.00</cbc:LineExtensionAmount><cac:Item><cac:ClassifiedTaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>5</cbc:Percent></cac:ClassifiedTaxCategory></cac:Item><cac:Price><cbc:PriceAmount currencyID="AED">1000.00</cbc:PriceAmount></cac:Price></cac:CreditNoteLine></CreditNote>$xml$,credit_number->>'credit_note_number',credit_number->>'issue_date',i.invoice_number,body::jsonb->>'issue_date');
 credit_xml_sha:=encode(sha256(convert_to(credit_xml,'UTF8')),'hex');
 if public.erp_record_credit_xml(1,credit_id,credit_xml,repeat('0',64))->>'status' is distinct from 'unavailable' then raise exception 'Bad XML fingerprint accepted';end if;
 outcome:=public.erp_record_credit_xml(1,credit_id,replace(credit_xml,'1050.00','1050.01'),encode(sha256(convert_to(replace(credit_xml,'1050.00','1050.01'),'UTF8')),'hex'));
 if outcome->>'status' is distinct from 'mismatch' then raise exception 'Incorrect XML total accepted: %',outcome;end if;
 outcome:=public.erp_record_credit_xml(1,credit_id,credit_xml,credit_xml_sha);
 if outcome->>'status' is distinct from 'matched' then raise exception 'Credit XML not reconciled: %',outcome;end if;
 outcome:=public.erp_credit_export_document(1,reviewer,credit_id);
 if outcome->>'status' is distinct from 'verified_credit_document' or outcome->>'xml_sha256' is distinct from credit_xml_sha or outcome->>'xml_text' is distinct from credit_xml or outcome->>'before_net_fils' is distinct from '300000' or outcome->>'after_net_fils' is distinct from '200000' or outcome ? 'grant_id' then raise exception 'Credit export not bound to archive';end if;
 if public.erp_credit_export_document(2,foreign_reviewer,credit_id) is not null then raise exception 'Foreign export accepted';end if;
 raise notice 'EINVOICE_CREDIT_XML_RECONCILIATION_SQL_PASS';
 outcome:=public.erp_post_einvoice_credit(1,reviewer,credit_id,credit_observation);
 if outcome->>'status' is distinct from 'posted' or outcome is distinct from public.erp_post_einvoice_credit(1,reviewer,credit_id,(select id from public.erp_einvoice_credit_observations where draft_id=credit_id order by observed_at desc limit 1)) then raise exception 'Credit posting not idempotent'; end if;
 if not exists(select 1 from public.erp_invoice_balances b where b.id=i.id and b.effective_total_fils=210000 and b.outstanding_fils=210000 and b.credited_fils=105000 and b.credit_number is null) then raise exception 'Partial credit balance wrong'; end if;
 if not exists(select 1 from public.erp_invoice_movements where event_id=credit_id and net_fils=-100000 and vat_fils=-5000 and total_fils=-105000) then raise exception 'Credit movement missing'; end if;
 outcome:=public.erp_list_einvoice_credit_workspace(1,reviewer);
 if not exists(select 1 from jsonb_array_elements(outcome->'plans') x where x->>'id'=credit_id::text and x->>'status'='posted' and x->>'reporting_status'='reported' and x->>'posted'='true' and not x ? 'payload') then raise exception 'Posted credit status missing';end if;
 raise notice 'EINVOICE_CREDIT_ACCOUNTING_POSTING_SQL_PASS';
 update public.erp_einvoice_live_tracking_jobs set next_check_at=clock_timestamp()-interval '1 second' where submission_id=rid;
 leased:=public.erp_live_claim_tracking(1); token:=(leased#>>'{lease,lease_token}')::uuid;
 outcome:=public.erp_live_finish_tracking(1,rid,token,200,observation||'{"source_id":"foreign"}'::jsonb);
 if outcome->>'status' is distinct from 'unconfirmed' or (select count(*) from public.erp_einvoice_live_observations where submission_id=rid)<>1 then raise exception 'Mismatch overwrote status'; end if;
 update public.erp_einvoice_live_tracking_jobs set next_check_at=clock_timestamp()-interval '1 second' where submission_id=rid;
 leased:=public.erp_live_claim_tracking(1); token:=(leased#>>'{lease,lease_token}')::uuid;
 update public.erp_einvoice_live_tracking_jobs set lease_until=clock_timestamp()-interval '1 second' where submission_id=rid;
 leased:=public.erp_live_claim_tracking(1); replacement_token:=(leased#>>'{lease,lease_token}')::uuid;
 if replacement_token is null or replacement_token=token or public.erp_live_finish_tracking(1,rid,token,200,observation)->>'status' is distinct from 'lease_lost' then raise exception 'Expired lease not fenced'; end if;
 outcome:=public.erp_live_finish_tracking(1,rid,replacement_token,200,observation||'{"tdd_status":"withdrawn"}'::jsonb);
 if outcome->>'status' is distinct from 'observed' or outcome->>'delay_seconds' is distinct from '3600' or (select reporting_status from public.erp_einvoice_live_observations where submission_id=rid order by observed_at desc,id desc limit 1)<>'withdrawn' then raise exception 'Later withdrawal not recorded'; end if;
 begin
   delete from public.erp_einvoice_live_observations where submission_id=rid;
   raise exception 'Observation history deleted';
 exception when invalid_parameter_value then null;
 end;
 outcome:=public.erp_list_live_submission_status(1,reviewer);
 if jsonb_array_length(outcome->'rows')<>1 or outcome#>>'{rows,0,reporting_status}' is distinct from 'withdrawn' or (outcome#>'{rows,0}') ? 'payload' or (outcome#>'{rows,0}') ? 'grant_id' then raise exception 'Register evidence wrong'; end if;
 begin
   perform public.erp_list_live_submission_status(2,reviewer);
   raise exception 'Foreign register accepted';
 exception when insufficient_privilege then null;
 end;
 raise notice 'EINVOICE_LIVE_TRACKING_QUEUE_SQL_FIXTURE_PASS';
 raise notice 'EINVOICE_LIVE_ATOMIC_SQL_FIXTURE_PASS';
end $$;
rollback;
do $$
begin
 if public.erp_live_credit_posting_enabled() or exists(select 1 from public.erp_einvoice_credit_postings) or public.erp_live_credit_issue_enabled() or exists(select 1 from public.erp_einvoice_credit_issuances) or public.erp_live_credit_draft_enabled() or exists(select 1 from public.erp_einvoice_credit_drafts) or public.erp_live_submission_release_enabled() or exists(select 1 from public.erp_einvoice_live_submissions) or exists(select 1 from public.erp_einvoice_live_validations) then raise exception 'Fixture did not roll back'; end if;
end $$;

-- Separate synthetic inbound fixture, always rolled back.
begin;
create or replace function public.erp_incoming_release_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $$select true$$;
do $$
declare u uuid; foreign_u uuid; attempt uuid:=gen_random_uuid(); e jsonb; r jsonb; doc uuid; h text; before_count bigint;
begin
 select reviewed_by into strict u from public.erp_einvoice_local_reviews;
 select id into strict foreign_u from auth.users where email like 'ci-b-%@example.com';
 update public.erp_company set trn='199000000100003' where id=1;
 select count(*) into before_count from public.erp_expenses;
 insert into public.erp_incoming_grants(company_id,attempt_id,taxpayer_id,grant_id,tin,scopes,approved_by) values(1,attempt,'txpay_ci_incoming','tgr_ci_incoming','1990000001',array['inbound:read','invoices:read','taxpayer:read'],u);
 e:=jsonb_build_object('provider_document_id','inv_ci_incoming','direction','inbound','currency','AED','invoice_type_code','380','buyer_trn','199000000100003','supplier_trn','199000000200003','supplier_name','Fictional supplier','invoice_number','CI-IN-001','issue_date',(clock_timestamp() at time zone 'Asia/Dubai')::date::text,'net_fils',500000,'vat_fils',25000,'total_fils',525000);
 r:=public.erp_incoming_ingest(1,u,attempt,e);doc:=(r->>'id')::uuid;
 if r->>'status' is distinct from 'received_for_review' or doc is null then raise exception 'Incoming fixture not received';end if;
 if public.erp_incoming_ingest(1,u,attempt,e)->>'status' is distinct from 'already_received' then raise exception 'Incoming retry duplicated';end if;
 if public.erp_incoming_ingest(1,u,attempt,e||'{"supplier_name":"Changed"}')->>'status' is distinct from 'conflict' then raise exception 'Changed evidence accepted';end if;
 if public.erp_incoming_ingest(1,u,attempt,e||'{"provider_document_id":"inv_ci_duplicate","invoice_number":"ci-in-001"}')->>'status' is distinct from 'conflict' then raise exception 'Supplier invoice duplicate accepted';end if;
 begin
  perform public.erp_incoming_ingest(1,u,attempt,e||'{"total_fils":525001}');
  raise exception 'Bad total accepted';
 exception when invalid_parameter_value then null;
 end;
 begin
  perform public.erp_incoming_ingest(1,foreign_u,attempt,e);
  raise exception 'Foreign user accepted';
 exception when insufficient_privilege then null;
 end;
 select evidence_sha256 into strict h from public.erp_incoming_documents where id=doc;
 begin
  perform public.erp_incoming_review(1,u,doc,repeat('0',64),'approved_for_accounting_review','Synthetic review');
  raise exception 'Bad review fingerprint accepted';
 exception when invalid_parameter_value then null;
 end;
 r:=public.erp_incoming_review(1,u,doc,h,'approved_for_accounting_review','Synthetic review');
 if r->>'status' is distinct from 'approved_for_accounting_review' or r->>'financial_posted' is distinct from 'false' then raise exception 'Incoming review failed';end if;
 r:=public.erp_list_incoming_workspace(1,u);
 if jsonb_array_length(r->'rows')<>1 or r#>>'{rows,0,status}' is distinct from 'approved_for_accounting_review' or (r#>'{rows,0}') ? 'grant_id' then raise exception 'Incoming inbox wrong';end if;
 if (select count(*) from public.erp_expenses)<>before_count then raise exception 'Incoming review posted expense';end if;
 raise notice 'EINVOICE_INCOMING_INBOX_REVIEW_PASS';
end $$;
rollback;
do $$begin
 if public.erp_incoming_release_enabled() or exists(select 1 from public.erp_incoming_documents) or exists(select 1 from public.erp_incoming_grants) then raise exception 'Incoming fixture rollback failed';end if;
end $$;

-- Synthetic parser evidence, no hosted IO.
do $$
declare x text; m jsonb; e jsonb;
begin
 x:=$xml$<Invoice xmlns="urn:oasis:names:specification:ubl:schema:xsd:Invoice-2" xmlns:cbc="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2" xmlns:cac="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2">
 <cbc:ID>CI-IN-XML</cbc:ID><cbc:IssueDate>2026-12-01</cbc:IssueDate><cbc:InvoiceTypeCode>380</cbc:InvoiceTypeCode><cbc:DocumentCurrencyCode>AED</cbc:DocumentCurrencyCode>
 <cac:AccountingSupplierParty><cac:Party><cbc:EndpointID schemeID="0235">1990000002</cbc:EndpointID><cac:PartyTaxScheme><cbc:CompanyID>199000000200003</cbc:CompanyID><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:PartyTaxScheme><cac:PartyLegalEntity><cbc:RegistrationName>Fictional supplier</cbc:RegistrationName></cac:PartyLegalEntity></cac:Party></cac:AccountingSupplierParty>
 <cac:AccountingCustomerParty><cac:Party><cbc:EndpointID schemeID="0235">1990000001</cbc:EndpointID><cac:PartyTaxScheme><cbc:CompanyID>199000000100003</cbc:CompanyID><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:PartyTaxScheme></cac:Party></cac:AccountingCustomerParty>
 <cac:TaxTotal><cbc:TaxAmount currencyID="AED">50.00</cbc:TaxAmount><cac:TaxSubtotal><cbc:TaxableAmount currencyID="AED">1000.00</cbc:TaxableAmount><cbc:TaxAmount currencyID="AED">50.00</cbc:TaxAmount><cac:TaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>5</cbc:Percent><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:TaxCategory></cac:TaxSubtotal></cac:TaxTotal>
 <cac:LegalMonetaryTotal><cbc:TaxExclusiveAmount currencyID="AED">1000.00</cbc:TaxExclusiveAmount><cbc:TaxInclusiveAmount currencyID="AED">1050.00</cbc:TaxInclusiveAmount><cbc:PayableAmount currencyID="AED">1050.00</cbc:PayableAmount></cac:LegalMonetaryTotal>
 <cac:InvoiceLine><cbc:InvoicedQuantity unitCode="EA">2</cbc:InvoicedQuantity><cbc:LineExtensionAmount currencyID="AED">1000.00</cbc:LineExtensionAmount><cac:Item><cbc:Name>Fictional goods</cbc:Name><cac:ClassifiedTaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>5</cbc:Percent></cac:ClassifiedTaxCategory></cac:Item><cac:Price><cbc:PriceAmount currencyID="AED">500.00</cbc:PriceAmount></cac:Price></cac:InvoiceLine></Invoice>$xml$;
 m:='{"document_id":"inv_ci_xml","invoice_number":"CI-IN-XML","status":"received","invoice_type_code":"380","currency":"AED","seller_id":"0235:1990000002","buyer_id":"0235:1990000001","total":"1050.00"}';
 e:=public.erp_incoming_parse_xml(x,m,'199000000100003');
 if e->>'total_fils' is distinct from '105000' or e->>'supplier_name' is distinct from 'Fictional supplier' or e->>'xml_sha256' is distinct from encode(sha256(convert_to(x,'UTF8')),'hex') then raise exception 'Inbound XML parser failed: %',e;end if;
 if public.erp_incoming_parse_xml(replace(x,'500.00','501.00'),m,'199000000100003') is not null or public.erp_incoming_parse_xml(x,m,'199000000300003') is not null or public.erp_incoming_parse_xml('<!DOCTYPE x>'||x,m,'199000000100003') is not null then raise exception 'Invalid incoming XML accepted';end if;
 raise notice 'EINVOICE_INCOMING_XML_PARSE_PASS';
end $$;

begin;
create or replace function public.erp_incoming_release_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $$select true$$;
create or replace function public.erp_incoming_accounting_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $$select true$$;

-- M17 candidate: no caller-supplied actor and no public financial grants outside
-- this rolled-back fixture. The underlying transaction keeps all accounting rules.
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
grant execute on function erp_private.session_supplier_payment(integer,uuid,uuid,bigint,date,text,boolean),erp_private.session_supplier_reversal(integer,uuid,text,boolean) to authenticated;
create function public.erp_session_supplier_payment(p_company integer,p_document uuid,p_request uuid,p_amount bigint,p_date date,p_reference text,p_confirmed boolean)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.session_supplier_payment(p_company,p_document,p_request,p_amount,p_date,p_reference,p_confirmed);
create function public.erp_session_supplier_reversal(p_company integer,p_payment uuid,p_reason text,p_confirmed boolean)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.session_supplier_reversal(p_company,p_payment,p_reason,p_confirmed);
revoke all on function public.erp_session_supplier_payment(integer,uuid,uuid,bigint,date,text,boolean),public.erp_session_supplier_reversal(integer,uuid,text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.erp_session_supplier_payment(integer,uuid,uuid,bigint,date,text,boolean),public.erp_session_supplier_reversal(integer,uuid,text,boolean) to authenticated;
create function erp_private.session_incoming_review(p_company integer,p_document uuid,p_hash text,p_decision text,p_reason text,p_project uuid,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $m17$
begin
 if p_confirmed is distinct from true or public.erp_current_live_admin_session(p_company) is distinct from true then raise exception 'Current authorized confirmation required' using errcode='42501';end if;
 return public.erp_incoming_review(p_company,auth.uid(),p_document,p_hash,p_decision,p_reason,p_project);
end $m17$;
revoke all on function erp_private.session_incoming_review(integer,uuid,text,text,text,uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function erp_private.session_incoming_review(integer,uuid,text,text,text,uuid,boolean) to authenticated;
create function public.erp_session_incoming_review(p_company integer,p_document uuid,p_hash text,p_decision text,p_reason text,p_project uuid,p_confirmed boolean)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.session_incoming_review(p_company,p_document,p_hash,p_decision,p_reason,p_project,p_confirmed);
revoke all on function public.erp_session_incoming_review(integer,uuid,text,text,text,uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.erp_session_incoming_review(integer,uuid,text,text,text,uuid,boolean) to authenticated;

create function erp_private.session_incoming_vat(p_company integer,p_document uuid,p_hash text,p_recoverable bigint,p_reference text,p_supply boolean,p_period boolean,p_payment boolean,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $m17$
begin
 if p_confirmed is distinct from true or public.erp_current_live_admin_session(p_company) is distinct from true then raise exception 'Current authorized confirmation required' using errcode='42501';end if;
 return public.erp_review_incoming_vat(p_company,auth.uid(),p_document,p_hash,p_recoverable,p_reference,p_supply,p_period,p_payment);
end $m17$;
revoke all on function erp_private.session_incoming_vat(integer,uuid,text,bigint,text,boolean,boolean,boolean,boolean) from public,anon,authenticated,service_role;
grant execute on function erp_private.session_incoming_vat(integer,uuid,text,bigint,text,boolean,boolean,boolean,boolean) to authenticated;
create function public.erp_session_incoming_vat(p_company integer,p_document uuid,p_hash text,p_recoverable bigint,p_reference text,p_supply boolean,p_period boolean,p_payment boolean,p_confirmed boolean)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.session_incoming_vat(p_company,p_document,p_hash,p_recoverable,p_reference,p_supply,p_period,p_payment,p_confirmed);
revoke all on function public.erp_session_incoming_vat(integer,uuid,text,bigint,text,boolean,boolean,boolean,boolean) from public,anon,authenticated,service_role;
grant execute on function public.erp_session_incoming_vat(integer,uuid,text,bigint,text,boolean,boolean,boolean,boolean) to authenticated;

create function erp_private.session_incoming_expense(p_company integer,p_document uuid,p_hash text,p_kind text,p_description text,p_allocations jsonb,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $m17$
begin
 if p_confirmed is distinct from true or public.erp_current_live_admin_session(p_company) is distinct from true then raise exception 'Current authorized confirmation required' using errcode='42501';end if;
 return public.erp_post_incoming_expense(p_company,auth.uid(),p_document,p_hash,p_kind,p_description,p_allocations);
end $m17$;
revoke all on function erp_private.session_incoming_expense(integer,uuid,text,text,text,jsonb,boolean) from public,anon,authenticated,service_role;
grant execute on function erp_private.session_incoming_expense(integer,uuid,text,text,text,jsonb,boolean) to authenticated;
create function public.erp_session_incoming_expense(p_company integer,p_document uuid,p_hash text,p_kind text,p_description text,p_allocations jsonb,p_confirmed boolean)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.session_incoming_expense(p_company,p_document,p_hash,p_kind,p_description,p_allocations,p_confirmed);
revoke all on function public.erp_session_incoming_expense(integer,uuid,text,text,text,jsonb,boolean) from public,anon,authenticated,service_role;
grant execute on function public.erp_session_incoming_expense(integer,uuid,text,text,text,jsonb,boolean) to authenticated;
do $$
declare u uuid; v uuid; attempt uuid:=gen_random_uuid(); doc uuid; h text; e jsonb; r jsonb; eid uuid; payment uuid; req uuid:=gen_random_uuid(); day date; project uuid; xml text; leased jsonb; lease uuid; session_claims jsonb; reviewer_claims jsonb; session_payment uuid; session_req uuid:=gen_random_uuid();
begin
 select reviewed_by into strict u from public.erp_einvoice_local_reviews;
 select id into strict v from auth.users where email like 'ci-independent-%@example.com';
 select id into project from public.erp_projects where company_id=1 order by id limit 1;
 update public.erp_company set trn='199000000100003' where id=1;
 insert into public.erp_incoming_grants(company_id,attempt_id,taxpayer_id,grant_id,tin,scopes,approved_by) values(1,attempt,'txpay_ci_incoming','tgr_ci_incoming','1990000001',array['inbound:read','invoices:read','taxpayer:read'],u);
 xml:=$xml$<Invoice xmlns="urn:oasis:names:specification:ubl:schema:xsd:Invoice-2" xmlns:cbc="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2" xmlns:cac="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2">
 <cbc:ID>CI-IN-XML</cbc:ID><cbc:IssueDate>2026-12-01</cbc:IssueDate><cbc:InvoiceTypeCode>380</cbc:InvoiceTypeCode><cbc:DocumentCurrencyCode>AED</cbc:DocumentCurrencyCode>
 <cac:AccountingSupplierParty><cac:Party><cbc:EndpointID schemeID="0235">1990000002</cbc:EndpointID><cac:PartyTaxScheme><cbc:CompanyID>199000000200003</cbc:CompanyID><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:PartyTaxScheme><cac:PartyLegalEntity><cbc:RegistrationName>Fictional supplier</cbc:RegistrationName></cac:PartyLegalEntity></cac:Party></cac:AccountingSupplierParty>
 <cac:AccountingCustomerParty><cac:Party><cbc:EndpointID schemeID="0235">1990000001</cbc:EndpointID><cac:PartyTaxScheme><cbc:CompanyID>199000000100003</cbc:CompanyID><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:PartyTaxScheme></cac:Party></cac:AccountingCustomerParty>
 <cac:TaxTotal><cbc:TaxAmount currencyID="AED">50.00</cbc:TaxAmount><cac:TaxSubtotal><cbc:TaxableAmount currencyID="AED">1000.00</cbc:TaxableAmount><cbc:TaxAmount currencyID="AED">50.00</cbc:TaxAmount><cac:TaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>5</cbc:Percent><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:TaxCategory></cac:TaxSubtotal></cac:TaxTotal>
 <cac:LegalMonetaryTotal><cbc:TaxExclusiveAmount currencyID="AED">1000.00</cbc:TaxExclusiveAmount><cbc:TaxInclusiveAmount currencyID="AED">1050.00</cbc:TaxInclusiveAmount><cbc:PayableAmount currencyID="AED">1050.00</cbc:PayableAmount></cac:LegalMonetaryTotal>
 <cac:InvoiceLine><cbc:InvoicedQuantity unitCode="EA">2</cbc:InvoicedQuantity><cbc:LineExtensionAmount currencyID="AED">1000.00</cbc:LineExtensionAmount><cac:Item><cbc:Name>Fictional goods</cbc:Name><cac:ClassifiedTaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>5</cbc:Percent></cac:ClassifiedTaxCategory></cac:Item><cac:Price><cbc:PriceAmount currencyID="AED">500.00</cbc:PriceAmount></cac:Price></cac:InvoiceLine></Invoice>$xml$;
 e:=public.erp_incoming_parse_xml(xml,$meta${"document_id":"inv_ci_xml","invoice_number":"CI-IN-XML","status":"received","invoice_type_code":"380","currency":"AED","seller_id":"0235:1990000002","buyer_id":"0235:1990000001","total":"1050.00"}$meta$::jsonb,'199000000100003');
 r:=public.erp_incoming_ingest(1,u,attempt,e);doc:=(r->>'id')::uuid;
 select evidence_sha256,issue_date into strict h,day from public.erp_incoming_documents where id=doc;
 -- Exercise all three incoming mutations using session-derived actors.
 select jsonb_build_object('sub',u,'session_id',s.id,'role','authenticated','is_anonymous',false) into strict session_claims from auth.sessions s where s.user_id=u order by s.created_at desc limit 1;
 select jsonb_build_object('sub',v,'session_id',s.id,'role','authenticated','is_anonymous',false) into strict reviewer_claims from auth.sessions s where s.user_id=v order by s.created_at desc limit 1;
 perform set_config('request.jwt.claims',session_claims::text,true);
 execute 'set local role authenticated';
 begin
   perform public.erp_session_incoming_review(1,doc,h,'approved_for_accounting_review','Synthetic review',null,false);
   raise exception 'Unconfirmed review accepted';
 exception when insufficient_privilege then null;end;
 begin
   perform public.erp_session_incoming_review(2,doc,h,'approved_for_accounting_review','Synthetic review',null,true);
   raise exception 'Foreign review accepted';
 exception when insufficient_privilege then null;end;
 perform public.erp_session_incoming_review(1,doc,h,'approved_for_accounting_review','Synthetic review',null,true);
 begin
   perform public.erp_session_incoming_vat(1,doc,h,0,'Synthetic tax evidence',true,false,false,true);
   raise exception 'Self review accepted';
 exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims',reviewer_claims::text,true);
 begin
   perform public.erp_session_incoming_vat(1,doc,h,0,'Synthetic tax evidence',true,false,false,false);
   raise exception 'Unconfirmed VAT review accepted';
 exception when insufficient_privilege then null;end;
 perform public.erp_session_incoming_vat(1,doc,h,0,'Synthetic tax evidence',true,false,false,true);
 execute 'reset role';
 update public.erp_members set active=false where user_id=u;
 perform set_config('request.jwt.claims',session_claims::text,true);
 execute 'set local role authenticated';
 begin
   perform public.erp_session_incoming_expense(1,doc,h,'material','Synthetic project supplies','[]',true);
   raise exception 'Disabled actor posted expense';
 exception when insufficient_privilege then null;end;
 execute 'reset role';
 update public.erp_members set active=true where user_id=u;
 execute 'set local role authenticated';
 r:=public.erp_session_incoming_expense(1,doc,h,'material','Synthetic project supplies',jsonb_build_array(jsonb_build_object('project_id',project,'net_fils',100000)),true);
 execute 'reset role';
 if not exists(select 1 from public.erp_incoming_reviews where document_id=doc and reviewed_by=u)
 or not exists(select 1 from public.erp_incoming_vat_reviews where document_id=doc and reviewed_by=v)
 or not exists(select 1 from public.erp_incoming_postings where document_id=doc and posted_by=u)
 then raise exception 'Incorrect session-bound accounting actor';end if;
 perform set_config('request.jwt.claims','{}',true);
 raise notice 'M17_SESSION_BOUND_INCOMING_ACCOUNTING_PASS';
 eid:=(r->>'expense_id')::uuid;
 if r->>'status' is distinct from 'posted' or not exists(select 1 from public.erp_expenses where id=eid and gross_fils=105000 and recoverable_vat_fils=0 and unallocated_net_fils=0) then raise exception 'Expense posting failed';end if;
 if public.erp_post_incoming_expense(1,u,doc,h,'material','Synthetic project supplies','[]')->>'expense_id' is distinct from eid::text then raise exception 'Posting retry duplicated';end if;
 r:=public.erp_record_supplier_payment(1,u,doc,req,40000,day,'CI payment 001');payment:=(r->>'id')::uuid;
 if public.erp_record_supplier_payment(1,u,doc,req,40000,day,'CI payment 001')->>'id' is distinct from payment::text then raise exception 'Payment retry duplicated';end if;
 begin
  perform public.erp_record_supplier_payment(1,u,doc,gen_random_uuid(),65001,day,'CI overpayment');
  raise exception 'Overpayment accepted';
 exception when invalid_parameter_value then null;
 end;
 r:=public.erp_list_supplier_payables(1,u);
 if r#>>'{rows,0,outstanding_fils}' is distinct from '65000' then raise exception 'Payable balance incorrect';end if;
 perform public.erp_reverse_supplier_payment(1,u,payment,'Synthetic correction');
 r:=public.erp_list_supplier_payables(1,u);
 if r#>>'{rows,0,outstanding_fils}' is distinct from '105000' then raise exception 'Payment reversal incorrect';end if;
 r:=public.erp_list_incoming_workspace(1,u);
 if r#>>'{rows,0,status}' is distinct from 'posted' or r#>>'{rows,0,expense_id}' is distinct from eid::text or r#>>'{rows,0,possible_existing_expense}' is distinct from 'false' then raise exception 'Posted incoming status incorrect';end if;

 -- Actual fiscal changes under synthetic session claims; these roll back.
 select jsonb_build_object('sub',u,'session_id',s.id,'role','authenticated','is_anonymous',false) into strict session_claims
 from auth.sessions s where s.user_id=u order by s.created_at desc limit 1;
 perform set_config('request.jwt.claims',session_claims::text,true);
 execute 'set local role authenticated';
 begin
   perform public.erp_session_supplier_payment(1,doc,session_req,10000,day,'CI scoped payment',false);
   raise exception 'Unconfirmed payment accepted';
 exception when insufficient_privilege then null;
 end;
 begin
   perform public.erp_session_supplier_payment(2,doc,session_req,10000,day,'CI scoped payment',true);
   raise exception 'Foreign payment accepted';
 exception when insufficient_privilege then null;
 end;
 r:=public.erp_session_supplier_payment(1,doc,session_req,10000,day,'CI scoped payment',true);
 session_payment:=(r->>'id')::uuid;
 if session_payment is null or r->>'transfer_initiated' is distinct from 'false' then raise exception 'Session payment failed';end if;
 if public.erp_session_supplier_payment(1,doc,session_req,10000,day,'CI scoped payment',true)->>'id' is distinct from session_payment::text then raise exception 'Scoped retry duplicated';end if;
 begin
   perform public.erp_session_supplier_reversal(1,session_payment,'CI scoped correction',false);
   raise exception 'Unconfirmed reversal accepted';
 exception when insufficient_privilege then null;
 end;
 execute 'reset role';
 if not exists(select 1 from public.erp_supplier_payment_entries where id=session_payment and recorded_by=u and company_id=1 and amount_fils=10000) then raise exception 'Incorrect payment actor';end if;
 update public.erp_members set active=false where user_id=u;
 execute 'set local role authenticated';
 begin
   perform public.erp_session_supplier_reversal(1,session_payment,'CI scoped correction',true);
   raise exception 'Disabled actor reversed payment';
 exception when insufficient_privilege then null;
 end;
 execute 'reset role';
 update public.erp_members set active=true where user_id=u;
 execute 'set local role authenticated';
 r:=public.erp_session_supplier_reversal(1,session_payment,'CI scoped correction',true);
 if r->>'status' is distinct from 'reversed' then raise exception 'Session reversal failed';end if;
 execute 'reset role';
 if not exists(select 1 from public.erp_supplier_payment_reversals where payment_id=session_payment and reversed_by=u) then raise exception 'Incorrect reversal actor';end if;
 if public.erp_list_supplier_payables(1,u)#>>'{rows,0,outstanding_fils}' is distinct from '105000' then raise exception 'Session reversal balance incorrect';end if;
 perform set_config('request.jwt.claims','{}',true);
 raise notice 'M17_SESSION_BOUND_PAYMENT_CANDIDATE_PASS';
 raise notice 'EINVOICE_INCOMING_ACCOUNTING_PAYMENT_PASS';
 perform public.erp_incoming_set_auto_sync(1,u,true);
 leased:=public.erp_incoming_claim_sync();lease:=(leased->>'lease_token')::uuid;
 if lease is null or public.erp_incoming_claim_sync() is not null or public.erp_incoming_sync_grant(1,u,attempt,lease) is null then raise exception 'Incoming lease invalid';end if;
 if public.erp_incoming_finish_sync(1,u,attempt,gen_random_uuid(),'{}')->>'status' is distinct from 'lease_lost' then raise exception 'Wrong lease accepted';end if;
 r:=public.erp_incoming_finish_sync(1,u,attempt,lease,'{"status":"page_checked","financial_posted":false,"received":0,"duplicates":1,"attention":0,"more_possible":true,"next_offset":1}');
 if r->>'next_offset' is distinct from '1' or r->>'status' is distinct from 'page_checked' then raise exception 'Sync cursor not persisted';end if;
 perform public.erp_incoming_set_auto_sync(1,u,false);
 if public.erp_incoming_claim_sync() is not null then raise exception 'Disabled sync claimed';end if;
 raise notice 'EINVOICE_INCOMING_SYNC_LEASE_PASS';
end $$;
rollback;
do $$begin
 if public.erp_incoming_accounting_enabled() or exists(select 1 from public.erp_incoming_postings) or exists(select 1 from public.erp_supplier_payment_entries) then raise exception 'Accounting fixture rollback failed';end if;
end $$;

begin;
create or replace function public.erp_incoming_onboarding_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $$select true$$;
do $$
declare u uuid; consent_id uuid:=gen_random_uuid(); claimed jsonb; r jsonb;
begin
 select reviewed_by into strict u from public.erp_einvoice_local_reviews;
 update public.erp_company set trn='199000000100003' where id=1;
 if not public.erp_incoming_auth_start(1,u,consent_id,'1990000001',repeat('a',64),repeat('b',64)) then raise exception 'Inbound consent start failed';end if;
 if public.erp_incoming_auth_start(1,u,gen_random_uuid(),'1990000001',repeat('c',64),repeat('d',64)) then raise exception 'Duplicate inbound consent started';end if;
 claimed:=public.erp_incoming_auth_claim(repeat('a',64));
 if claimed->>'attempt_id' is distinct from consent_id::text or public.erp_incoming_auth_claim(repeat('a',64)) is not null then raise exception 'Inbound state not single use';end if;
 if not public.erp_incoming_auth_finish(consent_id,true,'txpay_ci_auth','tgr_ci_auth','1990000001',array['inbound:read','invoices:read','taxpayer:read']) then raise exception 'Inbound grant not recorded';end if;
 r:=public.erp_incoming_setup_status(1,u);
 if r->>'state' is distinct from 'authorized' or r#>>'{auto_sync,enabled}' is distinct from 'false' or exists(select 1 from public.erp_wafeq_live_connections) then raise exception 'Inbound consent affected outgoing or sync';end if;
 raise notice 'EINVOICE_INCOMING_CONSENT_SQL_PASS';
end $$;
rollback;
do $$begin
 if public.erp_incoming_onboarding_enabled() or exists(select 1 from public.erp_incoming_auth_attempts) or exists(select 1 from public.erp_incoming_grants) then raise exception 'Consent fixture rollback failed';end if;
end $$;
