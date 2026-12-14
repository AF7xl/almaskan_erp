begin;
create table public.erp_einvoice_credit_check_jobs(
 draft_id uuid primary key references public.erp_einvoice_credit_issuances(draft_id),
 next_check_at timestamptz not null default(clock_timestamp()+interval '2 minutes'),
 lease_token uuid,lease_until timestamptz,
 failures integer not null default 0 check(failures between 0 and 8),
 check((lease_token is null)=(lease_until is null))
);
create index credit_check_due on public.erp_einvoice_credit_check_jobs(next_check_at,draft_id);
alter table public.erp_einvoice_credit_check_jobs enable row level security;
revoke all on public.erp_einvoice_credit_check_jobs from public,anon,authenticated,service_role;
create function public.erp_enqueue_credit_check() returns trigger language plpgsql security invoker set search_path=pg_catalog as $$
begin
 if old.status='validated' and new.status='submitting' then
  if not public.erp_live_credit_issue_enabled() then raise exception 'Credit release locked' using errcode='42501';end if;
  insert into public.erp_einvoice_credit_check_jobs(draft_id) values(new.draft_id) on conflict do nothing;
 end if;
 return new;
end $$;
revoke all on function public.erp_enqueue_credit_check() from public,anon,authenticated,service_role;
create trigger enqueue_credit_check after update of status on public.erp_einvoice_credit_issuances for each row execute function public.erp_enqueue_credit_check();
create function public.erp_claim_credit_check() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare j public.erp_einvoice_credit_check_jobs%rowtype; q public.erp_einvoice_credit_issuances%rowtype;
begin
 if not public.erp_live_credit_issue_enabled() or not public.erp_live_submission_release_enabled() then raise exception 'Credit release locked' using errcode='42501';end if;
 select x.* into j from public.erp_einvoice_credit_check_jobs x join public.erp_einvoice_credit_issuances c on c.draft_id=x.draft_id
 join public.erp_wafeq_live_connections l on l.company_id=c.company_id and l.attempt_id=c.connection_attempt_id and l.taxpayer_id=c.taxpayer_id and l.grant_id=c.grant_id and l.status='authorized' and l.requested_mode='outgoing'
 where c.status in ('submitting','uncertain','accepted') and x.next_check_at<=clock_timestamp() and (x.lease_until is null or x.lease_until<=clock_timestamp()) order by x.next_check_at,x.draft_id limit 1 for update of x skip locked;
 if not found then return null;end if;
 update public.erp_einvoice_credit_check_jobs set lease_token=gen_random_uuid(),lease_until=clock_timestamp()+interval '120 seconds' where draft_id=j.draft_id returning * into j;
 select * into strict q from public.erp_einvoice_credit_issuances where draft_id=j.draft_id;
 return jsonb_build_object('draft_id',q.draft_id,'company_id',q.company_id,'status',q.status,'document_id',q.document_id,'idempotency_key',q.idempotency_key,'taxpayer_id',q.taxpayer_id,'grant_id',q.grant_id,'lease_token',j.lease_token,'lease_until',j.lease_until);
end $$;
revoke all on function public.erp_claim_credit_check() from public,anon,authenticated,service_role;
create function public.erp_credit_check_active(p_company integer,p_draft uuid,p_lease uuid) returns boolean language sql security invoker set search_path=pg_catalog as $$
 select public.erp_live_credit_issue_enabled() and public.erp_live_submission_release_enabled() and exists(select 1 from public.erp_einvoice_credit_check_jobs j join public.erp_einvoice_credit_issuances q on q.draft_id=j.draft_id join public.erp_wafeq_live_connections l on l.company_id=q.company_id and l.attempt_id=q.connection_attempt_id and l.taxpayer_id=q.taxpayer_id and l.grant_id=q.grant_id and l.status='authorized' and l.requested_mode='outgoing' where q.company_id=p_company and q.draft_id=p_draft and q.status in ('submitting','uncertain','accepted') and j.lease_token=p_lease and j.lease_until>clock_timestamp())
$$;
revoke all on function public.erp_credit_check_active(integer,uuid,uuid) from public,anon,authenticated,service_role;
create function public.erp_finish_credit_check(p_company integer,p_draft uuid,p_lease uuid,p_receipt_http integer,p_receipt jsonb,p_doc_http integer,p_doc jsonb,p_retry_after integer default null) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare j public.erp_einvoice_credit_check_jobs%rowtype; result jsonb; n integer; delay_seconds integer;
begin
 if not public.erp_live_credit_issue_enabled() then raise exception 'Credit release locked' using errcode='42501';end if;
 select x.* into j from public.erp_einvoice_credit_check_jobs x join public.erp_einvoice_credit_issuances q on q.draft_id=x.draft_id where q.company_id=p_company and x.draft_id=p_draft for update of x;
 if not found or j.lease_token is distinct from p_lease or p_lease is null or j.lease_until<=clock_timestamp() then return jsonb_build_object('status','lease_lost');end if;
 if not public.erp_credit_check_active(p_company,p_draft,p_lease) then return jsonb_build_object('status','authorization_changed');end if;
 if p_doc_http=200 then result:=public.erp_credit_record_observation(p_company,p_draft,p_receipt_http,p_receipt,p_doc);end if;
 if result->>'status'='observed' then
  n:=0;delay_seconds:=case when result->>'delivery_status'='delivered_confirmed' and result->>'reporting_status'='reported' then 86400 when result->>'delivery_status' in ('failed','rejected','attention_required') or result->>'reporting_status' in ('not_compliant','withdrawn') then 3600 else 60 end;
 else
  n:=least(j.failures+1,8);delay_seconds:=least(3600,30*(2^n)::integer);
  if (p_receipt_http=429 or p_doc_http=429) and p_retry_after>=0 then delay_seconds:=greatest(delay_seconds,least(86400,p_retry_after));end if;
 end if;
 update public.erp_einvoice_credit_check_jobs set failures=n,lease_token=null,lease_until=null,next_check_at=clock_timestamp()+make_interval(secs=>delay_seconds) where draft_id=p_draft;
 return coalesce(result,jsonb_build_object('status','unconfirmed'))||jsonb_build_object('delay_seconds',delay_seconds);
end $$;
revoke all on function public.erp_finish_credit_check(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer) from public,anon,authenticated,service_role;
commit;