begin;
-- Owner-only queue, never a send queue. No production scheduler is installed.
create table public.erp_einvoice_live_tracking_jobs(
 submission_id uuid primary key references public.erp_einvoice_live_submissions(id),
 next_check_at timestamptz not null default clock_timestamp(),
 lease_token uuid,
 lease_until timestamptz,
 failures integer not null default 0 check(failures between 0 and 8),
 last_attempt_at timestamptz,
 check((lease_token is null)=(lease_until is null))
);
create index erp_live_tracking_due_idx on public.erp_einvoice_live_tracking_jobs(next_check_at,submission_id);
create table public.erp_einvoice_live_observations(
 id bigint generated always as identity primary key,
 submission_id uuid not null references public.erp_einvoice_live_submissions(id),
 document_id text not null check(document_id ~ '^inv_[A-Za-z0-9_-]{1,100}$'),
 delivery_status text not null check(delivery_status in ('queued','sending','retrying','attention_required','sent','received_by_ap','delivered_confirmed','forwarded','rejected','failed','not_applicable')),
 reporting_status text not null check(reporting_status in ('not_reported','reporting','reported','rejected','withdrawn')),
 response_sha256 text not null check(response_sha256 ~ '^[a-f0-9]{64}$'),
 observed_at timestamptz not null default clock_timestamp()
);
create index erp_live_observation_latest_idx on public.erp_einvoice_live_observations(submission_id,observed_at desc,id desc);
alter table public.erp_einvoice_live_tracking_jobs enable row level security;
alter table public.erp_einvoice_live_observations enable row level security;
revoke all on public.erp_einvoice_live_tracking_jobs,public.erp_einvoice_live_observations from public,anon,authenticated,service_role;
revoke all on sequence public.erp_einvoice_live_observations_id_seq from public,anon,authenticated,service_role;
create trigger live_observation_immutable before update or delete on public.erp_einvoice_live_observations for each row execute function public.erp_live_evidence_immutable();
create function public.erp_live_enqueue_tracking()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $$
begin
 if new.status='accepted' and old.status is distinct from 'accepted' then
   if not public.erp_live_submission_release_enabled() then raise exception 'Production release locked' using errcode='42501'; end if;
   insert into public.erp_einvoice_live_tracking_jobs(submission_id) values(new.id) on conflict(submission_id) do nothing;
 end if;
 return new;
end $$;
revoke all on function public.erp_live_enqueue_tracking() from public,anon,authenticated,service_role;
create trigger live_enqueue_tracking after update of status on public.erp_einvoice_live_submissions for each row execute function public.erp_live_enqueue_tracking();

-- Select and lease exactly one due document. Expired leases are replaceable;
-- a stale worker's token cannot finish the replacement lease.
create function public.erp_live_claim_tracking(p_company integer)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare j public.erp_einvoice_live_tracking_jobs%rowtype;
 r public.erp_einvoice_live_submissions%rowtype;
 e jsonb;
begin
 if not public.erp_live_submission_release_enabled() then raise exception 'Production release locked' using errcode='42501'; end if;
 select q.* into j from public.erp_einvoice_live_tracking_jobs q
 join public.erp_einvoice_live_submissions s on s.id=q.submission_id
 join public.erp_wafeq_live_connections l on l.company_id=s.company_id and l.status='authorized' and l.attempt_id=s.connection_attempt_id and l.grant_id=s.grant_id and l.taxpayer_id=s.taxpayer_id
 where s.company_id=p_company and s.status='accepted' and q.next_check_at<=clock_timestamp() and (q.lease_until is null or q.lease_until<=clock_timestamp())
 order by q.next_check_at,q.submission_id limit 1 for update of q skip locked;
 if not found then return null; end if;
 update public.erp_einvoice_live_tracking_jobs set lease_token=gen_random_uuid(),lease_until=clock_timestamp()+interval '120 seconds',last_attempt_at=clock_timestamp()
 where submission_id=j.submission_id returning * into j;
 select * into strict r from public.erp_einvoice_live_submissions where id=j.submission_id and company_id=p_company;
 select evidence into strict e from public.erp_einvoice_local_drafts where id=r.draft_id and company_id=p_company;
 return jsonb_build_object('lease',to_jsonb(j),'record',to_jsonb(r)||jsonb_build_object('net_fils',e->'net_fils','vat_fils',e->'vat_fils','total_fils',e->'total_fils'));
end $$;
revoke all on function public.erp_live_claim_tracking(integer) from public,anon,authenticated,service_role;

-- Atomic result + next due time. No provider status is accepted unless the
-- response independently identifies the original invoice, recipient and amount.
-- Failed reads preserve every prior verified observation. Raw provider body is
-- not retained in the observation register.
create function public.erp_live_finish_tracking(p_company integer,p_submission uuid,p_lease uuid,p_http integer,p_raw jsonb default null,p_retry_after integer default null)
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare
 j public.erp_einvoice_live_tracking_jobs%rowtype;
 r public.erp_einvoice_live_submissions%rowtype;
 e jsonb; d jsonb; p jsonb; delivery text; reporting text; amount text;
 matched boolean:=false; delay_seconds integer; n integer; t timestamptz;
begin
 if not public.erp_live_submission_release_enabled() then raise exception 'Production release locked' using errcode='42501'; end if;
 select q.* into j from public.erp_einvoice_live_tracking_jobs q join public.erp_einvoice_live_submissions s on s.id=q.submission_id where s.company_id=p_company and q.submission_id=p_submission for update of q;
 if not found or p_lease is null or j.lease_token is distinct from p_lease or j.lease_until<=clock_timestamp() then return jsonb_build_object('status','lease_lost'); end if;
 select * into strict r from public.erp_einvoice_live_submissions where id=p_submission and company_id=p_company;
 if r.status<>'accepted' or not exists(select 1 from public.erp_wafeq_live_connections l where l.company_id=p_company and l.status='authorized' and l.attempt_id=r.connection_attempt_id and l.grant_id=r.grant_id and l.taxpayer_id=r.taxpayer_id) then
   return jsonb_build_object('status','authorization_changed');
 end if;
 select evidence into strict e from public.erp_einvoice_local_drafts where id=r.draft_id and company_id=p_company;
 p:=r.payload::jsonb;
 if p_http=200 and jsonb_typeof(p_raw)='object' and octet_length(p_raw::text)<=262144 then
   d:=case when jsonb_typeof(p_raw->'document')='object' then p_raw->'document' when jsonb_typeof(p_raw->'invoice')='object' then p_raw->'invoice' when jsonb_typeof(p_raw->'data')='object' then p_raw->'data' else p_raw end;
   delivery:=d->>'delivery_status'; reporting:=d->>'tdd_status'; amount:=d->>'total';
   if coalesce(amount,'') ~ '^[0-9]{1,10}(\.[0-9]{1,2})?$' and coalesce(e->>'total_fils','') ~ '^[0-9]{1,13}$' then
     matched:=coalesce((d->>'document_id'=r.document_id or d->>'id'=r.document_id or d->>'invoice_id'=r.document_id)
       and (d->>'document_id' is null or d->>'document_id'=r.document_id)
       and (coalesce(d->>'id','') not like 'inv_%' or d->>'id'=r.document_id)
       and (coalesce(d->>'invoice_id','') not like 'inv_%' or d->>'invoice_id'=r.document_id)
       and d->>'source_id'=r.invoice_id::text and d->>'invoice_number'=p->>'invoice_number'
       and d->>'currency'='AED' and amount::numeric*100=(e->>'total_fils')::numeric
       and d->>'invoice_type_code'='380' and d->>'recipient_id'=p#>>'{customer,id}'
       and delivery in ('queued','sending','retrying','attention_required','sent','received_by_ap','delivered_confirmed','forwarded','rejected','failed','not_applicable')
       and reporting in ('not_reported','reporting','reported','rejected','withdrawn'),false);
   end if;
 end if;
 t:=clock_timestamp();
 if matched then
   insert into public.erp_einvoice_live_observations(submission_id,document_id,delivery_status,reporting_status,response_sha256,observed_at)
   values(r.id,r.document_id,delivery,reporting,encode(sha256(convert_to(p_raw::text,'UTF8')),'hex'),t);
   n:=0;
   delay_seconds:=case when delivery in ('attention_required','rejected','failed') or reporting in ('rejected','withdrawn') then 3600 when delivery in ('delivered_confirmed','not_applicable') and reporting='reported' then 86400 else 60 end;
 else
   n:=least(j.failures+1,8); delay_seconds:=least(3600,30*(2^n)::integer);
   if p_http=429 and p_retry_after>=0 then delay_seconds:=greatest(delay_seconds,least(86400,p_retry_after)); end if;
 end if;
 update public.erp_einvoice_live_tracking_jobs set lease_token=null,lease_until=null,failures=n,next_check_at=t+make_interval(secs=>delay_seconds)
 where submission_id=r.id and lease_token=p_lease;
 return jsonb_build_object('status',case when matched then 'observed' else 'unconfirmed' end,'failures',n,'delay_seconds',delay_seconds);
end $$;
revoke all on function public.erp_live_finish_tracking(integer,uuid,uuid,integer,jsonb,integer) from public,anon,authenticated,service_role;
commit;