begin;
create or replace function public.erp_live_independent_gate(p_company integer,p_user uuid,p_draft uuid,p_evidence text,p_payload_hash text,p_attempt uuid)
returns boolean language plpgsql security invoker set search_path=pg_catalog as $$
declare d public.erp_einvoice_local_drafts%rowtype; i public.erp_invoices%rowtype; e jsonb; refs jsonb; ref jsonb; n integer; prior_sum numeric:=0; previous record;
begin
 if not public.erp_live_submission_release_enabled() then return false; end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then return false; end if;
 select * into d from public.erp_einvoice_local_drafts where id=p_draft and company_id=p_company and content_sha256=p_evidence;
 if not found then return false; end if;
 e:=d.evidence;
 if e->>'history_mode' is distinct from 'linked' or e->>'prior_credit_count' is distinct from '0' or e->>'draft_status' is distinct from 'draft_prepared' or e->'send_enabled' is distinct from 'false'::jsonb or jsonb_typeof(e->'draft') is distinct from 'object' or encode(sha256(convert_to((e->'draft')::text,'UTF8')),'hex') is distinct from p_payload_hash then return false; end if;
 if not exists(select 1 from public.erp_live_independent_reviews r join public.erp_company_access a on a.company_id=r.company_id and a.user_id=r.reviewed_by join public.erp_members m on m.user_id=r.reviewed_by and m.active and m.role='admin' where r.company_id=p_company and r.draft_id=d.id and r.evidence_sha256=d.content_sha256 and r.grant_attempt=p_attempt and r.reviewed_by<>p_user and r.reviewed_at<=clock_timestamp() and r.expires_at>clock_timestamp()) then return false; end if;
 if not exists(select 1 from public.erp_einvoice_local_reviews r where r.draft_id=d.id and r.evidence_sha256=d.content_sha256 and not r.send_enabled) or not exists(select 1 from public.erp_wafeq_live_connections l where l.company_id=p_company and l.attempt_id=p_attempt and l.status='authorized' and l.requested_mode='outgoing') then return false; end if;
 select * into i from public.erp_invoices where id=d.invoice_id and company_id=p_company and version=d.source_version and status='issued' and kind='tax_invoice' and billing_mode='tax_percent';
 if not found or i.quote_id is null or i.family_id is null or i.net_fils::text is distinct from e->>'net_fils' or i.vat_fils::text is distinct from e->>'vat_fils' or i.total_fils::text is distinct from e->>'total_fils' or i.prior_net_fils::text is distinct from e->>'prior_net_fils' or i.supply_date::text is distinct from e->>'supply_date' then return false; end if;
 if exists(select 1 from public.erp_invoice_credits c join public.erp_invoices x on x.id=c.invoice_id and x.company_id=c.company_id where x.company_id=p_company and x.family_id=i.family_id) or exists(select 1 from public.erp_record_removals z join public.erp_invoices x on x.id=z.record_id and x.company_id=z.company_id where z.entity='erp_invoices' and x.company_id=p_company and x.family_id=i.family_id) then return false; end if;
 refs:=coalesce(e#>'{draft,preceding_invoices}','[]'::jsonb);
 if jsonb_typeof(refs)<>'array' or jsonb_array_length(refs)>20 then return false; end if;
 select count(*) into n from public.erp_invoices x where x.company_id=p_company and x.family_id=i.family_id and x.id<>i.id and x.issued_at<i.issued_at;
 if n<>jsonb_array_length(refs) or (select count(distinct value->>'invoice_number') from jsonb_array_elements(refs))<>n then return false; end if;
 for ref in select value from jsonb_array_elements(refs) loop
   select x.id,x.net_fils into previous from public.erp_invoices x
   join public.erp_einvoice_live_submissions s on s.invoice_id=x.id and s.company_id=x.company_id and s.source_version=x.version and s.status='accepted'
   join public.erp_einvoice_local_drafts p on p.id=s.draft_id and p.company_id=x.company_id and p.invoice_id=x.id
   join lateral (select o.delivery_status,o.reporting_status from public.erp_einvoice_live_observations o where o.submission_id=s.id and o.document_id=s.document_id order by o.observed_at desc,o.id desc limit 1) last on true
   where x.company_id=p_company and x.family_id=i.family_id and x.project_id=i.project_id and x.quote_id=i.quote_id and x.issued_at<i.issued_at and x.status='issued' and x.kind='tax_invoice' and x.invoice_number=ref->>'invoice_number'
   and p.evidence#>>'{draft,issue_date}'=ref->>'issue_date' and p.evidence#>>'{buyer_snapshot,trn}'=e#>>'{buyer_snapshot,trn}' and p.evidence#>>'{seller_snapshot,trn}'=e#>>'{seller_snapshot,trn}' and p.evidence->>'net_fils'=x.net_fils::text and last.delivery_status='delivered_confirmed' and last.reporting_status='reported';
   if not found then return false; end if;
   prior_sum:=prior_sum+previous.net_fils;
 end loop;
 return prior_sum=i.prior_net_fils and i.net_fils>0 and i.vat_fils=round(i.net_fils::numeric*0.05) and i.total_fils=i.net_fils+i.vat_fils and prior_sum+i.net_fils<=i.taxable_base_fils;
exception when others then return false;
end $$;

revoke all on function public.erp_live_independent_gate(integer,uuid,uuid,text,text,uuid) from public,anon,authenticated,service_role;
create function public.erp_live_enforce_independent_gate()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $$
begin
 if tg_op='INSERT' or (tg_op='UPDATE' and old.status='reserved' and new.status='submitting') then
   perform 1 from public.erp_projects p join public.erp_invoices i on i.project_id=p.id and i.company_id=p.company_id where i.company_id=new.company_id and i.id=new.invoice_id for update of p;
   if not found or not public.erp_live_independent_gate(new.company_id,new.approved_by,new.draft_id,new.evidence_sha256,new.payload_sha256,new.connection_attempt_id) then raise exception 'Independent production review required' using errcode='42501'; end if;
 end if;
 return new;
end $$;
revoke all on function public.erp_live_enforce_independent_gate() from public,anon,authenticated,service_role;
create trigger erp_live_enforce_independent_gate before insert or update on public.erp_einvoice_live_submissions for each row execute function public.erp_live_enforce_independent_gate();
-- Private trigger reads protected journal only after explicit administrator
-- access check. Existing financial and removal guards still run.
create function erp_private.block_live_billing_correction()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare invoice_key uuid; i public.erp_invoices%rowtype;
begin
 if tg_table_name='erp_invoice_credits' then invoice_key:=new.invoice_id;
 elsif tg_table_name='erp_record_removals' then
   if new.entity<>'erp_invoices' then return new; end if;
   invoice_key:=new.record_id;
 else return new;
 end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501'; end if;
 select * into i from public.erp_invoices where id=invoice_key and company_id=new.company_id;
 if not found then return new; end if;
 perform 1 from public.erp_projects p where p.company_id=i.company_id and p.id=i.project_id for update;
 if exists(select 1 from public.erp_einvoice_live_submissions s join public.erp_invoices x on x.id=s.invoice_id and x.company_id=s.company_id where x.company_id=i.company_id and (x.id=i.id or (i.family_id is not null and x.family_id=i.family_id))) then
   raise exception 'Electronic billing history locked; use controlled electronic correction workflow' using errcode='42501';
 end if;
 return new;
end $$;
revoke all on function erp_private.block_live_billing_correction() from public,anon,authenticated,service_role;
create trigger zz_block_live_invoice_credit before insert on public.erp_invoice_credits for each row execute function erp_private.block_live_billing_correction();
create trigger zz_block_live_invoice_removal before insert on public.erp_record_removals for each row execute function erp_private.block_live_billing_correction();
commit;