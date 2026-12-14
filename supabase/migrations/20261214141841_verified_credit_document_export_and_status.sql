begin;
CREATE OR REPLACE FUNCTION public.erp_list_einvoice_credit_workspace(p_company integer, p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare originals jsonb; plans jsonb;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501'; end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.updated_at desc,x.id desc),'[]'::jsonb) into originals from (
 select s.id,s.company_id,d.evidence#>>'{draft,invoice_number}' as invoice_number,d.evidence#>>'{buyer_snapshot,name}' as buyer_name,
 (d.evidence->>'net_fils')::bigint as net_fils,(d.evidence->>'vat_fils')::bigint as vat_fils,
 (d.evidence->>'net_fils')::bigint-coalesce(c.net,0) as available_net_fils,(d.evidence->>'vat_fils')::bigint-coalesce(c.vat,0) as available_vat_fils,s.updated_at
 from public.erp_einvoice_live_submissions s join public.erp_einvoice_local_drafts d on d.id=s.draft_id and d.company_id=s.company_id and d.invoice_id=s.invoice_id
 join lateral (select o.delivery_status,o.reporting_status from public.erp_einvoice_live_observations o where o.submission_id=s.id and o.document_id=s.document_id order by o.observed_at desc,o.id desc limit 1) last on true
 left join lateral (select sum(z.net_fils)::bigint net,sum(z.vat_fils)::bigint vat from public.erp_einvoice_credit_drafts z where z.original_submission_id=s.id and z.company_id=s.company_id and not exists(select 1 from public.erp_einvoice_credit_abandonments a where a.draft_id=z.id)) c on true
 where s.company_id=p_company and s.status='accepted' and last.delivery_status='delivered_confirmed' and last.reporting_status='reported'
 and coalesce(d.evidence->>'net_fils','') ~ '^[0-9]{1,13}$' and coalesce(d.evidence->>'vat_fils','') ~ '^[0-9]{1,13}$'
 order by s.updated_at desc,s.id desc limit 51) x;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.prepared_at desc,x.id desc),'[]'::jsonb) into plans from (
 select c.id,c.company_id,c.original_submission_id,c.original_invoice_number,c.net_fils,c.vat_fils,c.total_fils,c.reason,c.prepared_at,case when a.draft_id is not null then 'abandoned' when p.draft_id is not null then 'posted' else coalesce(q.status,'planned_locally') end as status,q.credit_note_number,q.issue_date,last.delivery_status,last.reporting_status,last.id as observation_id,p.draft_id is not null as posted,x.observation_id is not null as xml_verified
 from public.erp_einvoice_credit_drafts c left join public.erp_einvoice_credit_abandonments a on a.draft_id=c.id left join public.erp_einvoice_credit_issuances q on q.draft_id=c.id and q.company_id=c.company_id left join lateral(select z.id,z.delivery_status,z.reporting_status from public.erp_einvoice_credit_observations z where z.draft_id=c.id and z.document_id=q.document_id order by z.observed_at desc,z.id desc limit 1) last on true left join public.erp_einvoice_credit_postings p on p.draft_id=c.id and p.company_id=c.company_id left join public.erp_einvoice_credit_xml_evidence x on x.observation_id=last.id and x.draft_id=c.id and x.company_id=c.company_id and x.document_id=q.document_id where c.company_id=p_company order by c.prepared_at desc,c.id desc limit 51) x;
 return jsonb_build_object('company_id',p_company,'environment','live','send_enabled',false,'financial_posted',false,'planning_enabled',false,
 'originals',(select coalesce(jsonb_agg(value order by ordinality),'[]'::jsonb) from jsonb_array_elements(originals) with ordinality where ordinality<=50),
 'plans',(select coalesce(jsonb_agg(value order by ordinality),'[]'::jsonb) from jsonb_array_elements(plans) with ordinality where ordinality<=50),
 'truncated',jsonb_array_length(originals)>50 or jsonb_array_length(plans)>50);
end $function$
;
revoke all on function public.erp_list_einvoice_credit_workspace(integer,uuid) from public,anon,authenticated,service_role;
grant execute on function public.erp_list_einvoice_credit_workspace(integer,uuid) to service_role;
-- Read-only, company-scoped export from immutable reported evidence.
-- The owner-only RPC stays unavailable to the current runtime pending the
-- release role design. The credit XML, not a PDF rendering, is authoritative.
create function public.erp_credit_export_document(p_company integer,p_user uuid,p_draft uuid)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare d public.erp_einvoice_credit_drafts%rowtype;q public.erp_einvoice_credit_issuances%rowtype;o public.erp_einvoice_credit_observations%rowtype;x public.erp_einvoice_credit_xml_evidence%rowtype;e jsonb;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 select * into d from public.erp_einvoice_credit_drafts where id=p_draft and company_id=p_company;
 if not found then return null;end if;
 select * into q from public.erp_einvoice_credit_issuances where draft_id=d.id and company_id=p_company and status='accepted';
 if not found then return null;end if;
 select * into o from public.erp_einvoice_credit_observations where draft_id=d.id and document_id=q.document_id order by observed_at desc,id desc limit 1;
 if not found or o.delivery_status<>'delivered_confirmed' or o.reporting_status<>'reported' then return null;end if;
 select * into x from public.erp_einvoice_credit_xml_evidence where observation_id=o.id and draft_id=d.id and company_id=p_company and document_id=q.document_id;
 if not found then return null;end if;
 select l.evidence into strict e from public.erp_einvoice_live_submissions s join public.erp_einvoice_local_drafts l on l.id=s.draft_id and l.company_id=s.company_id and l.content_sha256=d.original_evidence_sha256 where s.id=d.original_submission_id and s.company_id=p_company;
 return jsonb_build_object('status','verified_credit_document','environment','live','company_id',p_company,'draft_id',d.id,'credit_note_number',q.credit_note_number,'issue_date',q.issue_date::text,
 'original_invoice_number',d.original_invoice_number,'original_issue_date',d.original_issue_date::text,'seller',e->'seller_snapshot','buyer',e->'buyer_snapshot',
 'reason',d.reason,'reason_code',q.payload::jsonb->>'credit_note_reason_code','before_net_fils',d.original_net_fils-d.previous_credit_net_fils,'after_net_fils',d.remaining_net_fils,
 'net_fils',d.net_fils,'vat_fils',d.vat_fils,'total_fils',d.total_fils,'xml_verified',true,'xml_text',x.xml_text,'xml_sha256',x.xml_sha256,'send_enabled',false);
end $$;
revoke all on function public.erp_credit_export_document(integer,uuid,uuid) from public,anon,authenticated,service_role;
commit;