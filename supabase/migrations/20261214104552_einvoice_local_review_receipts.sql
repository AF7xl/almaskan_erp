begin;
-- Historical local review receipts are not send authorizations.
create table public.erp_einvoice_local_reviews(
 draft_id uuid primary key references public.erp_einvoice_local_drafts(id),
 reviewed_by uuid not null,
 reviewed_at timestamptz not null default now(),
 evidence_sha256 text not null check(evidence_sha256 ~ '^[a-f0-9]{64}$'),
 send_enabled boolean not null default false check(not send_enabled)
);
alter table public.erp_einvoice_local_reviews enable row level security;
revoke all on public.erp_einvoice_local_reviews from public,anon,authenticated,service_role;
grant select,insert on public.erp_einvoice_local_reviews to service_role;

create function public.erp_record_einvoice_local_review(p_company integer,p_draft uuid,p_user uuid,p_fingerprint text)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $fn$
declare
 d public.erp_einvoice_local_drafts%rowtype;
 i public.erp_invoices%rowtype;
 r public.erp_einvoice_local_reviews%rowtype;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then
   raise exception 'Company access denied' using errcode='42501';
 end if;
 select * into d from public.erp_einvoice_local_drafts where id=p_draft and company_id=p_company;
 if not found or p_fingerprint is distinct from d.content_sha256 or d.evidence->>'send_enabled' is distinct from 'false' or d.evidence->>'draft_status' is distinct from 'draft_prepared' then
   raise exception 'Draft evidence unavailable' using errcode='22023';
 end if;
 select * into i from public.erp_invoices where company_id=p_company and id=d.invoice_id for share;
 if not found or i.version is distinct from d.source_version or i.status<>'issued' or i.kind<>'tax_invoice'
    or exists(select 1 from public.erp_invoice_credits c where c.company_id=p_company and c.invoice_id=d.invoice_id)
    or exists(select 1 from public.erp_record_removals m where m.company_id=p_company and m.entity='erp_invoices' and m.record_id=d.invoice_id) then
   raise exception 'Source is not eligible for local review' using errcode='22023';
 end if;
 insert into public.erp_einvoice_local_reviews(draft_id,reviewed_by,evidence_sha256) values(d.id,p_user,d.content_sha256) on conflict(draft_id) do nothing;
 select * into r from public.erp_einvoice_local_reviews where draft_id=d.id;
 if r.evidence_sha256 is distinct from d.content_sha256 or r.send_enabled then raise exception 'Review evidence invalid'; end if;
 return jsonb_build_object('status','local_review_recorded','draft_id',r.draft_id,'reviewed_at',r.reviewed_at,'send_enabled',false);
end
$fn$;
revoke all on function public.erp_record_einvoice_local_review(integer,uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.erp_record_einvoice_local_review(integer,uuid,uuid,text) to service_role;
commit;
