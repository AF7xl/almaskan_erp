begin;
-- Private record loader for the outgoing workflow. No runtime execution grant.
create function public.erp_live_load_workflow_record(p_company integer,p_user uuid,p_kind text,p_id uuid)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare d public.erp_einvoice_local_drafts%rowtype; v public.erp_einvoice_live_validations%rowtype; r public.erp_einvoice_live_submissions%rowtype; l public.erp_wafeq_live_connections%rowtype; result jsonb; body text;
begin
 if not public.erp_live_submission_release_enabled() then raise exception 'Production release locked' using errcode='42501'; end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501'; end if;
 if p_kind='draft' then
   select * into d from public.erp_einvoice_local_drafts where id=p_id and company_id=p_company;
 elsif p_kind='validation' then
   select * into v from public.erp_einvoice_live_validations where id=p_id and company_id=p_company;
   if not found then return null; end if;
   select * into d from public.erp_einvoice_local_drafts where id=v.draft_id and company_id=p_company;
 elsif p_kind='submission' then
   select * into r from public.erp_einvoice_live_submissions where id=p_id and company_id=p_company;
   if not found then return null; end if;
   select * into d from public.erp_einvoice_local_drafts where id=r.draft_id and company_id=p_company;
 else return null;
 end if;
 if not found then return null; end if;
 select * into l from public.erp_wafeq_live_connections where company_id=p_company and status='authorized' and requested_mode='outgoing' and approved_scopes=array['invoices:read','invoices:write','taxpayer:read'];
 if not found then return null; end if;
 if p_kind<>'submission' then
   if not exists(select 1 from public.erp_einvoice_local_reviews x where x.draft_id=d.id and x.evidence_sha256=d.content_sha256 and not x.send_enabled) then return null; end if;
   if not exists(select 1 from public.erp_invoices i where i.id=d.invoice_id and i.company_id=p_company and i.version=d.source_version and i.kind='tax_invoice' and i.status='issued' and not exists(select 1 from public.erp_invoice_credits c where c.company_id=p_company and c.invoice_id=i.id) and not exists(select 1 from public.erp_record_removals x where x.company_id=p_company and x.entity='erp_invoices' and x.record_id=i.id)) then return null; end if;
 end if;
 if p_kind='draft' then
   if exists(select 1 from public.erp_einvoice_live_submissions s where s.company_id=p_company and s.invoice_id=d.invoice_id) or jsonb_typeof(d.evidence->'draft') is distinct from 'object' then return null; end if;
   body:=(d.evidence->'draft')::text;
   result:=jsonb_build_object('draft_id',d.id,'company_id',p_company,'invoice_id',d.invoice_id,'source_version',d.source_version,'evidence_sha256',d.content_sha256,'connection_attempt_id',l.attempt_id,'taxpayer_id',l.taxpayer_id,'grant_id',l.grant_id,'payload',body,'payload_sha256',encode(sha256(convert_to(body,'UTF8')),'hex'));
 elsif p_kind='validation' then
   if v.connection_attempt_id is distinct from l.attempt_id or v.taxpayer_id is distinct from l.taxpayer_id or v.grant_id is distinct from l.grant_id or v.validated_at<clock_timestamp()-interval '10 minutes' then return null; end if;
   result:=to_jsonb(v)||jsonb_build_object('validation_id',v.id,'invoice_id',d.invoice_id,'source_version',d.source_version,'evidence_sha256',d.content_sha256);
 else
   if r.connection_attempt_id is distinct from l.attempt_id or r.taxpayer_id is distinct from l.taxpayer_id or r.grant_id is distinct from l.grant_id then return null; end if;
   result:=to_jsonb(r);
 end if;
 return result||jsonb_build_object('net_fils',d.evidence->'net_fils','vat_fils',d.evidence->'vat_fils','total_fils',d.evidence->'total_fils');
end $$;
revoke all on function public.erp_live_load_workflow_record(integer,uuid,text,uuid) from public,anon,authenticated,service_role;
commit;