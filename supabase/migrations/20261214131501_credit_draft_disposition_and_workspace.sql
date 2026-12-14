begin;
create table public.erp_einvoice_credit_abandonments(
 draft_id uuid primary key references public.erp_einvoice_credit_drafts(id),
 abandoned_by uuid not null,
 reason text not null check(length(btrim(reason)) between 8 and 800),
 abandoned_at timestamptz not null default clock_timestamp()
);
alter table public.erp_einvoice_credit_abandonments enable row level security;
revoke all on public.erp_einvoice_credit_abandonments from public,anon,authenticated,service_role;
create trigger erp_einvoice_credit_abandonment_immutable before update or delete on public.erp_einvoice_credit_abandonments for each row execute function public.erp_live_evidence_immutable();
create or replace function public.erp_prepare_live_credit_draft(p_company integer,p_user uuid,p_original uuid,p_request uuid,p_net bigint,p_reason text)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare r public.erp_einvoice_live_submissions%rowtype; d public.erp_einvoice_local_drafts%rowtype; i public.erp_invoices%rowtype;
 existing public.erp_einvoice_credit_drafts%rowtype; o record; prior_net bigint; prior_vat bigint; amounts jsonb; why text; result public.erp_einvoice_credit_drafts%rowtype;
begin
 if not public.erp_live_credit_draft_enabled() then raise exception 'Credit draft release locked' using errcode='42501'; end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501'; end if;
 why:=btrim(p_reason);
 if p_request is null or p_net is null or why is null or length(why) not between 8 and 800 then raise exception 'Credit amount, reason and request ID required' using errcode='22023'; end if;
 select * into r from public.erp_einvoice_live_submissions where id=p_original and company_id=p_company for update;
 if not found then raise exception 'Original unavailable' using errcode='22023'; end if;
 select * into existing from public.erp_einvoice_credit_drafts where company_id=p_company and request_id=p_request;
 if found then
   if existing.original_submission_id<>p_original or existing.prepared_by<>p_user or existing.net_fils<>p_net or existing.reason<>why then raise exception 'Request identity reused for different intent' using errcode='22023'; end if;
   return to_jsonb(existing)||jsonb_build_object('status',case when exists(select 1 from public.erp_einvoice_credit_abandonments x where x.draft_id=existing.id) then 'abandoned' else 'planned_locally' end,'send_enabled',false,'financial_posted',false);
 end if;
 if r.status<>'accepted' or r.document_id is null then raise exception 'Confirmed original electronic invoice required' using errcode='22023'; end if;
 select delivery_status,reporting_status into o from public.erp_einvoice_live_observations where submission_id=r.id and document_id=r.document_id order by observed_at desc,id desc limit 1;
 if not found or o.delivery_status<>'delivered_confirmed' or o.reporting_status<>'reported' then raise exception 'Original delivery and reporting not confirmed' using errcode='22023'; end if;
 select * into strict d from public.erp_einvoice_local_drafts where id=r.draft_id and company_id=p_company and invoice_id=r.invoice_id;
 select * into strict i from public.erp_invoices where id=r.invoice_id and company_id=p_company;
 if i.status<>'issued' or i.kind<>'tax_invoice' or i.billing_mode<>'tax_percent' or i.version<>r.source_version or d.content_sha256<>r.evidence_sha256
 or d.evidence->>'net_fils' is distinct from i.net_fils::text or d.evidence->>'vat_fils' is distinct from i.vat_fils::text or d.evidence->>'total_fils' is distinct from i.total_fils::text
 or r.payload::jsonb is distinct from d.evidence->'draft' or d.evidence#>>'{draft,invoice_number}' is distinct from i.invoice_number
 or i.total_fils<>i.net_fils+i.vat_fils
 or exists(select 1 from public.erp_invoice_credits c where c.company_id=p_company and c.invoice_id=i.id)
 or exists(select 1 from public.erp_record_removals z where z.company_id=p_company and z.entity='erp_invoices' and z.record_id=i.id)
 then raise exception 'Original financial evidence not eligible' using errcode='22023'; end if;
 select coalesce(sum(net_fils),0),coalesce(sum(vat_fils),0) into prior_net,prior_vat from public.erp_einvoice_credit_drafts c where c.original_submission_id=r.id and not exists(select 1 from public.erp_einvoice_credit_abandonments x where x.draft_id=c.id);
 amounts:=public.erp_credit_amounts(i.net_fils,i.vat_fils,prior_net,prior_vat,p_net);
 insert into public.erp_einvoice_credit_drafts(company_id,original_submission_id,original_invoice_id,original_document_id,original_evidence_sha256,original_invoice_number,original_issue_date,request_id,prepared_by,reason,original_net_fils,original_vat_fils,previous_credit_net_fils,previous_credit_vat_fils,net_fils,vat_fils)
 values(p_company,r.id,i.id,r.document_id,r.evidence_sha256,i.invoice_number,(d.evidence#>>'{draft,issue_date}')::date,p_request,p_user,why,i.net_fils,i.vat_fils,prior_net,prior_vat,p_net,(amounts->>'vat_fils')::bigint) returning * into result;
 return to_jsonb(result)||jsonb_build_object('status','planned_locally','send_enabled',false,'financial_posted',false);
end $$;

revoke all on function public.erp_prepare_live_credit_draft(integer,uuid,uuid,uuid,bigint,text) from public,anon,authenticated,service_role;
create function public.erp_abandon_live_credit_draft(p_company integer,p_user uuid,p_draft uuid,p_reason text)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare c public.erp_einvoice_credit_drafts%rowtype; newest uuid; why text;
begin
 if not public.erp_live_credit_draft_enabled() then raise exception 'Credit draft release locked' using errcode='42501'; end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501'; end if;
 why:=btrim(p_reason);
 if why is null or length(why) not between 8 and 800 then raise exception 'Abandonment reason required' using errcode='22023'; end if;
 select * into c from public.erp_einvoice_credit_drafts where id=p_draft and company_id=p_company;
 if not found then raise exception 'Draft unavailable' using errcode='22023'; end if;
 perform 1 from public.erp_einvoice_live_submissions where id=c.original_submission_id and company_id=p_company for update;
 if not found then raise exception 'Original unavailable' using errcode='22023'; end if;
 if exists(select 1 from public.erp_einvoice_credit_abandonments x where x.draft_id=c.id) then return jsonb_build_object('status','abandoned','id',c.id,'send_enabled',false,'financial_posted',false); end if;
 select d.id into newest from public.erp_einvoice_credit_drafts d where d.original_submission_id=c.original_submission_id and not exists(select 1 from public.erp_einvoice_credit_abandonments x where x.draft_id=d.id) order by d.prepared_at desc,d.id desc limit 1;
 if newest is distinct from c.id then raise exception 'Abandon the newest active draft first' using errcode='22023'; end if;
 insert into public.erp_einvoice_credit_abandonments(draft_id,abandoned_by,reason) values(c.id,p_user,why);
 return jsonb_build_object('status','abandoned','id',c.id,'send_enabled',false,'financial_posted',false);
end $$;
revoke all on function public.erp_abandon_live_credit_draft(integer,uuid,uuid,text) from public,anon,authenticated,service_role;
grant select(id,company_id,original_submission_id,original_invoice_number,net_fils,vat_fils,total_fils,reason,prepared_at) on public.erp_einvoice_credit_drafts to service_role;
grant select(draft_id,abandoned_at) on public.erp_einvoice_credit_abandonments to service_role;
create function public.erp_list_einvoice_credit_workspace(p_company integer,p_user uuid)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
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
 select c.id,c.company_id,c.original_submission_id,c.original_invoice_number,c.net_fils,c.vat_fils,c.total_fils,c.reason,c.prepared_at,case when a.draft_id is null then 'planned_locally' else 'abandoned' end as status
 from public.erp_einvoice_credit_drafts c left join public.erp_einvoice_credit_abandonments a on a.draft_id=c.id where c.company_id=p_company order by c.prepared_at desc,c.id desc limit 51) x;
 return jsonb_build_object('company_id',p_company,'environment','live','send_enabled',false,'financial_posted',false,'planning_enabled',false,
 'originals',(select coalesce(jsonb_agg(value order by ordinality),'[]'::jsonb) from jsonb_array_elements(originals) with ordinality where ordinality<=50),
 'plans',(select coalesce(jsonb_agg(value order by ordinality),'[]'::jsonb) from jsonb_array_elements(plans) with ordinality where ordinality<=50),
 'truncated',jsonb_array_length(originals)>50 or jsonb_array_length(plans)>50);
end $$;
revoke all on function public.erp_list_einvoice_credit_workspace(integer,uuid) from public,anon,authenticated,service_role;
grant execute on function public.erp_list_einvoice_credit_workspace(integer,uuid) to service_role;
commit;