begin;
create function public.erp_credit_load_candidate(p_company integer,p_user uuid,p_draft uuid) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare d public.erp_einvoice_credit_drafts%rowtype; s public.erp_einvoice_live_submissions%rowtype; q public.erp_einvoice_credit_issuances%rowtype; v public.erp_einvoice_credit_reviews%rowtype; e jsonb;
begin
 if not public.erp_credit_review_current(p_company,p_user,p_draft) then return null;end if;
 select * into strict d from public.erp_einvoice_credit_drafts where id=p_draft and company_id=p_company;
 select * into strict s from public.erp_einvoice_live_submissions where id=d.original_submission_id and company_id=p_company;
 select * into q from public.erp_einvoice_credit_issuances where draft_id=p_draft and company_id=p_company;
 if not found or q.reserved_by<>p_user or q.connection_attempt_id<>s.connection_attempt_id or q.taxpayer_id<>s.taxpayer_id or q.grant_id<>s.grant_id then return null;end if;
 select * into strict v from public.erp_einvoice_credit_reviews where draft_id=d.id;
 select evidence into strict e from public.erp_einvoice_local_drafts where id=s.draft_id and company_id=p_company and content_sha256=s.evidence_sha256;
 return jsonb_build_object('plan',to_jsonb(d)||jsonb_build_object('status','planned_locally'),
 'original',to_jsonb(s)||jsonb_build_object('net_fils',e->'net_fils','vat_fils',e->'vat_fils','total_fils',e->'total_fils'),
 'issuance',to_jsonb(q),'review',jsonb_build_object('independent_review',true,'original_delivery_status','delivered_confirmed','original_reporting_status','reported','number_reserved',true,'credit_note_number',q.credit_note_number,'issue_date',q.issue_date,'reason_code',v.reason_code));
end $$;
revoke all on function public.erp_credit_load_candidate(integer,uuid,uuid) from public,anon,authenticated,service_role;
commit;