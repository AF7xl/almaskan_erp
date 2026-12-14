begin;
grant select(submission_id,document_id,delivery_status,reporting_status,observed_at,id) on public.erp_einvoice_live_observations to service_role;
grant select(submission_id,next_check_at,failures,last_attempt_at) on public.erp_einvoice_live_tracking_jobs to service_role;
create function public.erp_list_live_submission_status(p_company integer,p_user uuid)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare result jsonb;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501'; end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.updated_at desc,x.id desc),'[]'::jsonb) into result from (
 select s.id,s.company_id,s.invoice_id,s.draft_id,s.status,s.document_id,s.submission_status,s.updated_at,
 d.evidence#>>'{draft,invoice_number}' as invoice_number,d.evidence#>>'{buyer_snapshot,name}' as buyer_name,d.evidence->'total_fils' as total_fils,
 o.delivery_status,o.reporting_status,o.observed_at,j.next_check_at,j.last_attempt_at,j.failures
 from public.erp_einvoice_live_submissions s
 join public.erp_einvoice_local_drafts d on d.id=s.draft_id and d.company_id=s.company_id and d.invoice_id=s.invoice_id
 left join lateral (select z.delivery_status,z.reporting_status,z.observed_at from public.erp_einvoice_live_observations z where z.submission_id=s.id and z.document_id=s.document_id order by z.observed_at desc,z.id desc limit 1) o on true
 left join public.erp_einvoice_live_tracking_jobs j on j.submission_id=s.id
 where s.company_id=p_company order by s.updated_at desc,s.id desc limit 51
 ) x;
 return jsonb_build_object('company_id',p_company,'environment','live','send_enabled',false,'rows',coalesce((select jsonb_agg(value order by ordinality) from jsonb_array_elements(result) with ordinality where ordinality<=50),'[]'::jsonb),'truncated',jsonb_array_length(result)>50);
end $$;
revoke all on function public.erp_list_live_submission_status(integer,uuid) from public,anon,authenticated,service_role;
grant execute on function public.erp_list_live_submission_status(integer,uuid) to service_role;
create function public.erp_live_store_validation(p_company integer,p_draft uuid,p_user uuid,p_payload text,p_hash text,p_response jsonb,p_attempt uuid,p_taxpayer text,p_grant text)
returns uuid language plpgsql security invoker set search_path=pg_catalog as $$
declare d public.erp_einvoice_local_drafts%rowtype; i public.erp_invoices%rowtype; v uuid;
begin
 if not public.erp_live_submission_release_enabled() then raise exception 'Production release locked' using errcode='42501'; end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501'; end if;
 select * into d from public.erp_einvoice_local_drafts where id=p_draft and company_id=p_company;
 if not found or not exists(select 1 from public.erp_einvoice_local_reviews r where r.draft_id=d.id and r.evidence_sha256=d.content_sha256 and not r.send_enabled) then raise exception 'Reviewed draft required' using errcode='22023'; end if;
 select * into i from public.erp_invoices where id=d.invoice_id and company_id=p_company for update;
 if not found or i.version is distinct from d.source_version or i.status<>'issued' or i.kind<>'tax_invoice' or exists(select 1 from public.erp_invoice_credits c where c.company_id=p_company and c.invoice_id=i.id) or exists(select 1 from public.erp_record_removals x where x.company_id=p_company and x.entity='erp_invoices' and x.record_id=i.id) then raise exception 'Source changed' using errcode='22023'; end if;
 if p_payload is null or p_payload::jsonb is distinct from d.evidence->'draft' or p_response->>'invoice_id' is distinct from i.invoice_number or p_response->>'effective_recipient_id' is distinct from p_payload::jsonb#>>'{customer,id}' or p_response->>'profile_execution_id' is distinct from '00000000' then raise exception 'Validation mismatch' using errcode='22023'; end if;
 if not exists(select 1 from public.erp_wafeq_live_connections l where l.company_id=p_company and l.status='authorized' and l.requested_mode='outgoing' and l.attempt_id=p_attempt and l.taxpayer_id=p_taxpayer and l.grant_id=p_grant) then raise exception 'Outgoing grant required' using errcode='42501'; end if;
 if exists(select 1 from public.erp_einvoice_live_submissions s where s.company_id=p_company and s.invoice_id=i.id) then raise exception 'Original already reserved' using errcode='22023'; end if;
 insert into public.erp_einvoice_live_validations(company_id,draft_id,connection_attempt_id,taxpayer_id,grant_id,payload,payload_sha256,response) values(p_company,p_draft,p_attempt,p_taxpayer,p_grant,p_payload,p_hash,p_response) returning id into v;
 return v;
end $$;
revoke all on function public.erp_live_store_validation(integer,uuid,uuid,text,text,jsonb,uuid,text,text) from public,anon,authenticated,service_role;
create function public.erp_live_confirm_and_reserve(p_company integer,p_validation uuid,p_user uuid,p_hash text)
returns uuid language plpgsql security invoker set search_path=pg_catalog as $$
declare v public.erp_einvoice_live_validations%rowtype;
begin
 if not public.erp_live_submission_release_enabled() then raise exception 'Production release locked' using errcode='42501'; end if;
 select * into v from public.erp_einvoice_live_validations where id=p_validation and company_id=p_company for update;
 if not found or v.payload_sha256 is distinct from p_hash or v.validated_at<clock_timestamp()-interval '10 minutes' then raise exception 'Validation expired or changed' using errcode='22023'; end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501'; end if;
 insert into public.erp_einvoice_live_approvals(validation_id,approved_by) values(p_validation,p_user) on conflict(validation_id) do nothing;
 return public.erp_live_reserve_validated_invoice(p_company,p_validation,p_user);
end $$;
revoke all on function public.erp_live_confirm_and_reserve(integer,uuid,uuid,text) from public,anon,authenticated,service_role;
commit;