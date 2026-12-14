begin;
-- Periodic scans are opt-in, grant-specific and never activated by onboarding.
create table public.erp_incoming_sync_jobs(
 company_id integer primary key references public.erp_incoming_grants(company_id),
 attempt_id uuid not null references public.erp_incoming_grants(attempt_id),
 authorized_by uuid not null,
 enabled boolean not null default false,
 next_offset integer not null default 0 check(next_offset between 0 and 10000),
 next_check_at timestamptz not null default clock_timestamp(),
 lease_token uuid,lease_until timestamptz,
 failures integer not null default 0 check(failures between 0 and 8),
 last_status text not null default 'not_started' check(last_status in ('not_started','page_checked','unconfirmed','needs_attention')),
 last_checked_at timestamptz,
 last_received integer not null default 0 check(last_received>=0),
 last_duplicates integer not null default 0 check(last_duplicates>=0),
 last_attention integer not null default 0 check(last_attention>=0),
 check((lease_token is null)=(lease_until is null))
);
alter table public.erp_incoming_sync_jobs enable row level security;
revoke all on public.erp_incoming_sync_jobs from public,anon,authenticated,service_role;
create index incoming_sync_due on public.erp_incoming_sync_jobs(next_check_at,company_id) where enabled;
create function public.erp_incoming_set_auto_sync(p_company integer,p_user uuid,p_enabled boolean) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare g jsonb;
begin
 g:=public.erp_incoming_load_grant(p_company,p_user);
 if g is null or p_enabled is null then raise exception 'Inbound authorization required' using errcode='42501';end if;
 insert into public.erp_incoming_sync_jobs(company_id,attempt_id,authorized_by,enabled) values(p_company,(g->>'attempt_id')::uuid,p_user,p_enabled)
 on conflict(company_id) do update set enabled=excluded.enabled,authorized_by=excluded.authorized_by,attempt_id=excluded.attempt_id,next_offset=0,next_check_at=clock_timestamp(),lease_token=null,lease_until=null,failures=0;
 return jsonb_build_object('status','configured','enabled',p_enabled,'financial_posted',false);
end $$;
revoke all on function public.erp_incoming_set_auto_sync(integer,uuid,boolean) from public,anon,authenticated,service_role;
create function public.erp_incoming_claim_sync() returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare j public.erp_incoming_sync_jobs%rowtype;
begin
 if not public.erp_incoming_release_enabled() then return null;end if;
 select x.* into j from public.erp_incoming_sync_jobs x join public.erp_incoming_grants g on g.company_id=x.company_id and g.attempt_id=x.attempt_id and g.revoked_at is null
 where x.enabled and x.next_check_at<=clock_timestamp() and (x.lease_until is null or x.lease_until<=clock_timestamp()) and public.erp_incoming_load_grant(x.company_id,x.authorized_by) is not null
 order by x.next_check_at,x.company_id limit 1 for update of x skip locked;
 if not found then return null;end if;
 update public.erp_incoming_sync_jobs set lease_token=gen_random_uuid(),lease_until=clock_timestamp()+interval '150 seconds' where company_id=j.company_id returning * into j;
 return jsonb_build_object('company_id',j.company_id,'user_id',j.authorized_by,'attempt_id',j.attempt_id,'offset',j.next_offset,'lease_token',j.lease_token,'lease_until',j.lease_until);
end $$;
revoke all on function public.erp_incoming_claim_sync() from public,anon,authenticated,service_role;
create function public.erp_incoming_sync_grant(p_company integer,p_user uuid,p_attempt uuid,p_lease uuid) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare g jsonb;
begin
 if not exists(select 1 from public.erp_incoming_sync_jobs j where j.company_id=p_company and j.authorized_by=p_user and j.attempt_id=p_attempt and j.enabled and j.lease_token=p_lease and j.lease_until>clock_timestamp()) then return null;end if;
 g:=public.erp_incoming_load_grant(p_company,p_user);
 if g->>'attempt_id' is distinct from p_attempt::text then return null;end if;
 return g;
end $$;
revoke all on function public.erp_incoming_sync_grant(integer,uuid,uuid,uuid) from public,anon,authenticated,service_role;
create function public.erp_incoming_sync_ingest(p_company integer,p_user uuid,p_attempt uuid,p_lease uuid,p_meta jsonb,p_xml text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
begin
 perform 1 from public.erp_incoming_sync_jobs where company_id=p_company for update;
 if public.erp_incoming_sync_grant(p_company,p_user,p_attempt,p_lease) is null then raise exception 'Sync lease lost' using errcode='42501';end if;
 return public.erp_incoming_ingest_xml(p_company,p_user,p_attempt,p_meta,p_xml);
end $$;
revoke all on function public.erp_incoming_sync_ingest(integer,uuid,uuid,uuid,jsonb,text) from public,anon,authenticated,service_role;
create function public.erp_incoming_finish_sync(p_company integer,p_user uuid,p_attempt uuid,p_lease uuid,p_result jsonb) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare j public.erp_incoming_sync_jobs%rowtype; n integer; delta integer; offset_next integer; received integer:=0; duplicates integer:=0; attention integer:=0; st text:='unconfirmed';
begin
 select * into j from public.erp_incoming_sync_jobs where company_id=p_company for update;
 if not found or public.erp_incoming_sync_grant(p_company,p_user,p_attempt,p_lease) is null then return jsonb_build_object('status','lease_lost');end if;
 -- Worker reads exactly one item per page. Never advance beyond a checked
 -- page; restart at newest periodically to catch shifting offset lists.
 if p_result->>'status'='page_checked' and p_result->'financial_posted'='false'::jsonb and p_result->>'received' in ('0','1') and p_result->>'duplicates' in ('0','1') and p_result->>'attention' in ('0','1') and p_result->>'more_possible' in ('true','false') then
  received:=(p_result->>'received')::integer;duplicates:=(p_result->>'duplicates')::integer;attention:=(p_result->>'attention')::integer;
  if received+duplicates+attention<=1 and p_result->>'next_offset'=(j.next_offset+received+duplicates+attention)::text then
   st:=case when attention>0 then 'needs_attention' else 'page_checked' end;
  end if;
 end if;
 if st='unconfirmed' then n:=least(j.failures+1,8);delta:=least(3600,60*(2^n)::integer);offset_next:=j.next_offset;
 else
  n:=0;offset_next:=case when p_result->>'more_possible'='true' and j.next_offset<10000 then j.next_offset+1 else 0 end;
  delta:=case when offset_next=0 then 900 else 60 end;
 end if;
 update public.erp_incoming_sync_jobs set lease_token=null,lease_until=null,failures=n,next_offset=offset_next,next_check_at=clock_timestamp()+make_interval(secs=>delta),last_status=st,last_checked_at=clock_timestamp(),last_received=received,last_duplicates=duplicates,last_attention=attention where company_id=p_company;
 return jsonb_build_object('status',st,'next_offset',offset_next,'delay_seconds',delta);
end $$;
revoke all on function public.erp_incoming_finish_sync(integer,uuid,uuid,uuid,jsonb) from public,anon,authenticated,service_role;
commit;