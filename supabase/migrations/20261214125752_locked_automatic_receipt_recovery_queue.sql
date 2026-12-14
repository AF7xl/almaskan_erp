begin;
create table public.erp_einvoice_live_recovery_jobs(
 submission_id uuid primary key references public.erp_einvoice_live_submissions(id),
 next_check_at timestamptz not null default(clock_timestamp()+interval '2 minutes'),
 lease_token uuid,lease_until timestamptz,
 failures integer not null default 0 check(failures between 0 and 8),
 check((lease_token is null)=(lease_until is null))
);
create index erp_live_recovery_due on public.erp_einvoice_live_recovery_jobs(next_check_at,submission_id);
alter table public.erp_einvoice_live_recovery_jobs enable row level security;
revoke all on public.erp_einvoice_live_recovery_jobs from public,anon,authenticated,service_role;
create function public.erp_enqueue_live_recovery()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $$
begin
 if old.status='reserved' and new.status='submitting' then
   if not public.erp_live_submission_release_enabled() then raise exception 'Production release locked' using errcode='42501'; end if;
   insert into public.erp_einvoice_live_recovery_jobs(submission_id) values(new.id) on conflict do nothing;
 end if;
 return new;
end $$;
revoke all on function public.erp_enqueue_live_recovery() from public,anon,authenticated,service_role;
create trigger live_enqueue_recovery after update of status on public.erp_einvoice_live_submissions for each row execute function public.erp_enqueue_live_recovery();
create function public.erp_live_claim_recovery()
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare j public.erp_einvoice_live_recovery_jobs%rowtype; r public.erp_einvoice_live_submissions%rowtype;
begin
 if not public.erp_live_submission_release_enabled() then raise exception 'Production release locked' using errcode='42501'; end if;
 select q.* into j from public.erp_einvoice_live_recovery_jobs q join public.erp_einvoice_live_submissions s on s.id=q.submission_id join public.erp_wafeq_live_connections l on l.company_id=s.company_id and l.attempt_id=s.connection_attempt_id and l.taxpayer_id=s.taxpayer_id and l.grant_id=s.grant_id and l.status='authorized' and l.requested_mode='outgoing'
 where s.status in ('submitting','uncertain') and q.next_check_at<=clock_timestamp() and (q.lease_until is null or q.lease_until<=clock_timestamp())
 order by q.next_check_at,q.submission_id limit 1 for update of q skip locked;
 if not found then return null; end if;
 update public.erp_einvoice_live_recovery_jobs set lease_token=gen_random_uuid(),lease_until=clock_timestamp()+interval '120 seconds' where submission_id=j.submission_id returning * into j;
 select * into strict r from public.erp_einvoice_live_submissions where id=j.submission_id;
 return jsonb_build_object('company_id',r.company_id,'submission_id',r.id,'taxpayer_id',r.taxpayer_id,'grant_id',r.grant_id,'idempotency_key',r.idempotency_key,'lease_token',j.lease_token,'lease_until',j.lease_until);
end $$;
revoke all on function public.erp_live_claim_recovery() from public,anon,authenticated,service_role;
create function public.erp_live_recovery_lease_active(p_company integer,p_submission uuid,p_lease uuid)
returns boolean language sql security invoker set search_path=pg_catalog as $$
 select public.erp_live_submission_release_enabled() and exists(
 select 1 from public.erp_einvoice_live_recovery_jobs q join public.erp_einvoice_live_submissions s on s.id=q.submission_id join public.erp_wafeq_live_connections l on l.company_id=s.company_id and l.attempt_id=s.connection_attempt_id and l.taxpayer_id=s.taxpayer_id and l.grant_id=s.grant_id and l.status='authorized' and l.requested_mode='outgoing'
 where s.company_id=p_company and s.id=p_submission and s.status in ('submitting','uncertain') and q.lease_token=p_lease and q.lease_until>clock_timestamp())
$$;
revoke all on function public.erp_live_recovery_lease_active(integer,uuid,uuid) from public,anon,authenticated,service_role;
create function public.erp_live_finish_recovery(p_company integer,p_submission uuid,p_lease uuid,p_receipt_http integer,p_receipt jsonb,p_document_http integer,p_document jsonb,p_retry_after integer default null)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare j public.erp_einvoice_live_recovery_jobs%rowtype; r public.erp_einvoice_live_submissions%rowtype; d jsonb; e jsonb; p jsonb; doc text; st text; amount text; matched boolean:=false; n integer; delay_seconds integer;
begin
 if not public.erp_live_submission_release_enabled() then raise exception 'Production release locked' using errcode='42501'; end if;
 select q.* into j from public.erp_einvoice_live_recovery_jobs q join public.erp_einvoice_live_submissions s on s.id=q.submission_id where s.company_id=p_company and q.submission_id=p_submission for update of q;
 if not found or p_lease is null or j.lease_token is distinct from p_lease or j.lease_until<=clock_timestamp() then return jsonb_build_object('status','lease_lost'); end if;
 select * into strict r from public.erp_einvoice_live_submissions where id=p_submission and company_id=p_company for update;
 if r.status='accepted' then return jsonb_build_object('status','already_accepted'); end if;
 if not public.erp_live_recovery_lease_active(p_company,p_submission,p_lease) then return jsonb_build_object('status','authorization_changed'); end if;
 doc:=p_receipt->>'document_id';st:=p_receipt->>'status';
 if jsonb_typeof(p_receipt)='object' and octet_length(p_receipt::text)<=262144 and p_receipt->'success' is distinct from 'false'::jsonb and coalesce(doc,'') ~ '^inv_[A-Za-z0-9_-]{1,100}$' and ((p_receipt_http=202 and st in ('queued','reporting_only')) or (p_receipt_http=200 and st in ('delivered','failed'))) and p_document_http=200 and jsonb_typeof(p_document)='object' and octet_length(p_document::text)<=262144 then
   select evidence into strict e from public.erp_einvoice_local_drafts where id=r.draft_id and company_id=p_company;
   p:=r.payload::jsonb;
   d:=case when jsonb_typeof(p_document->'document')='object' then p_document->'document' when jsonb_typeof(p_document->'invoice')='object' then p_document->'invoice' when jsonb_typeof(p_document->'data')='object' then p_document->'data' else p_document end;
   amount:=d->>'total';
   if coalesce(amount,'') ~ '^[0-9]{1,10}(\.[0-9]{1,2})?$' and coalesce(e->>'total_fils','') ~ '^[0-9]{1,13}$' then
    matched:=coalesce((d->>'document_id'=doc or d->>'id'=doc or d->>'invoice_id'=doc) and (d->>'document_id' is null or d->>'document_id'=doc)
      and (coalesce(d->>'id','') !~ '^inv_' or d->>'id'=doc) and (coalesce(d->>'invoice_id','') !~ '^inv_' or d->>'invoice_id'=doc)
      and d->>'source_id'=r.invoice_id::text and d->>'invoice_number'=p->>'invoice_number' and d->>'currency'='AED' and amount::numeric*100=(e->>'total_fils')::numeric and d->>'invoice_type_code'='380' and d->>'recipient_id'=p#>>'{customer,id}',false);
   end if;
 end if;
 if matched then
   if public.erp_live_finish_submission(p_company,p_submission,r.status,'accepted',doc,st) then
     update public.erp_einvoice_live_recovery_jobs set lease_token=null,lease_until=null where submission_id=r.id;
     return jsonb_build_object('status','accepted');
   end if;
 end if;
 n:=least(j.failures+1,8);delay_seconds:=least(3600,30*(2^n)::integer);
 if (p_receipt_http=429 or p_document_http=429) and p_retry_after>=0 then delay_seconds:=greatest(delay_seconds,least(86400,p_retry_after)); end if;
 update public.erp_einvoice_live_recovery_jobs set failures=n,lease_token=null,lease_until=null,next_check_at=clock_timestamp()+make_interval(secs=>delay_seconds) where submission_id=r.id;
 return jsonb_build_object('status','unconfirmed','delay_seconds',delay_seconds);
end $$;
revoke all on function public.erp_live_finish_recovery(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer) from public,anon,authenticated,service_role;
commit;