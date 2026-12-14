begin;
-- Credit planning only. No financial posting, tax numbering or provider IO.
create function public.erp_live_credit_draft_enabled()
returns boolean language sql stable security invoker set search_path=pg_catalog as $$select false$$;
revoke all on function public.erp_live_credit_draft_enabled() from public,anon,authenticated,service_role;
create table public.erp_einvoice_credit_drafts(
 id uuid primary key default gen_random_uuid(),
 company_id integer not null references public.erp_company(id),
 original_submission_id uuid not null references public.erp_einvoice_live_submissions(id),
 original_invoice_id uuid not null references public.erp_invoices(id),
 original_document_id text not null check(original_document_id ~ '^inv_[A-Za-z0-9_-]{1,100}$'),
 original_evidence_sha256 text not null check(original_evidence_sha256 ~ '^[a-f0-9]{64}$'),
 original_invoice_number text not null check(length(btrim(original_invoice_number)) between 1 and 64),
 original_issue_date date not null,
 request_id uuid not null,
 prepared_by uuid not null,
 reason text not null check(length(btrim(reason)) between 8 and 800),
 original_net_fils bigint not null check(original_net_fils between 1 and 1000000000000),
 original_vat_fils bigint not null check(original_vat_fils>=0),
 previous_credit_net_fils bigint not null check(previous_credit_net_fils>=0),
 previous_credit_vat_fils bigint not null check(previous_credit_vat_fils>=0),
 net_fils bigint not null check(net_fils>0),
 vat_fils bigint not null check(vat_fils>=0),
 total_fils bigint generated always as (net_fils+vat_fils) stored,
 remaining_net_fils bigint generated always as (original_net_fils-previous_credit_net_fils-net_fils) stored,
 remaining_vat_fils bigint generated always as (original_vat_fils-previous_credit_vat_fils-vat_fils) stored,
 prepared_at timestamptz not null default clock_timestamp(),
 unique(company_id,request_id),
 check(original_vat_fils=round(original_net_fils::numeric*0.05)),
 check(previous_credit_net_fils+net_fils<=original_net_fils),
 check(previous_credit_vat_fils+vat_fils<=original_vat_fils),
 check(previous_credit_vat_fils=round(previous_credit_net_fils::numeric*0.05)),
 check(previous_credit_vat_fils+vat_fils=round((previous_credit_net_fils+net_fils)::numeric*0.05))
);
create index erp_einvoice_credit_drafts_original_idx on public.erp_einvoice_credit_drafts(original_submission_id,prepared_at,id);
alter table public.erp_einvoice_credit_drafts enable row level security;
revoke all on public.erp_einvoice_credit_drafts from public,anon,authenticated,service_role;
create trigger erp_einvoice_credit_draft_immutable before update or delete on public.erp_einvoice_credit_drafts for each row execute function public.erp_live_evidence_immutable();

-- Calculate cumulative VAT in integer fils. Independent per-credit rounding
-- could over/under-credit VAT after repeated small reductions.
create function public.erp_credit_amounts(p_original_net bigint,p_original_vat bigint,p_prior_net bigint,p_prior_vat bigint,p_credit_net bigint)
returns jsonb language plpgsql immutable security invoker set search_path=pg_catalog as $$
declare v bigint;
begin
 if p_original_net is null or p_original_vat is null or p_prior_net is null or p_prior_vat is null or p_credit_net is null
 or p_original_net not between 1 and 1000000000000 or p_original_vat<>round(p_original_net::numeric*0.05)
 or p_prior_net<0 or p_prior_net>p_original_net or p_prior_vat<>round(p_prior_net::numeric*0.05)
 or p_credit_net<=0 or p_credit_net>p_original_net-p_prior_net then
  raise exception 'Credit exceeds remaining original amount or original VAT is unsupported' using errcode='22023';
 end if;
 v:=round((p_prior_net+p_credit_net)::numeric*0.05)::bigint-p_prior_vat;
 return jsonb_build_object('net_fils',p_credit_net,'vat_fils',v,'total_fils',p_credit_net+v,'remaining_net_fils',p_original_net-p_prior_net-p_credit_net,'remaining_vat_fils',p_original_vat-p_prior_vat-v);
end $$;
revoke all on function public.erp_credit_amounts(bigint,bigint,bigint,bigint,bigint) from public,anon,authenticated,service_role;

-- Owner-only immutable planning register. The original journal row is
-- locked before aggregate/read/insert, preventing simultaneous over-reservation.
-- A repeated request ID returns the same plan only for identical intent.
create function public.erp_prepare_live_credit_draft(p_company integer,p_user uuid,p_original uuid,p_request uuid,p_net bigint,p_reason text)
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
   return to_jsonb(existing)||jsonb_build_object('status','planned_locally','send_enabled',false,'financial_posted',false);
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
 select coalesce(sum(net_fils),0),coalesce(sum(vat_fils),0) into prior_net,prior_vat from public.erp_einvoice_credit_drafts where original_submission_id=r.id;
 amounts:=public.erp_credit_amounts(i.net_fils,i.vat_fils,prior_net,prior_vat,p_net);
 insert into public.erp_einvoice_credit_drafts(company_id,original_submission_id,original_invoice_id,original_document_id,original_evidence_sha256,original_invoice_number,original_issue_date,request_id,prepared_by,reason,original_net_fils,original_vat_fils,previous_credit_net_fils,previous_credit_vat_fils,net_fils,vat_fils)
 values(p_company,r.id,i.id,r.document_id,r.evidence_sha256,i.invoice_number,(d.evidence#>>'{draft,issue_date}')::date,p_request,p_user,why,i.net_fils,i.vat_fils,prior_net,prior_vat,p_net,(amounts->>'vat_fils')::bigint) returning * into result;
 return to_jsonb(result)||jsonb_build_object('status','planned_locally','send_enabled',false,'financial_posted',false);
end $$;
revoke all on function public.erp_prepare_live_credit_draft(integer,uuid,uuid,uuid,bigint,text) from public,anon,authenticated,service_role;
commit;