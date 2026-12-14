begin;
create function public.erp_incoming_onboarding_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $$select false$$;
revoke all on function public.erp_incoming_onboarding_enabled() from public,anon,authenticated,service_role;
create table public.erp_incoming_auth_attempts(
 id uuid primary key,
 company_id integer not null references public.erp_company(id),
 initiator uuid not null,
 expected_tin text not null check(expected_tin ~ '^1[0-9]{9}$'),
 external_id text not null unique check(external_id='almaskan-inbound-'||id::text),
 state_hash text unique check(state_hash is null or state_hash ~ '^[0-9a-f]{64}$'),
 pkce_verifier text check(pkce_verifier is null or pkce_verifier ~ '^[A-Za-z0-9_-]{43,128}$'),
 status text not null default 'pending' check(status in ('pending','exchanging','authorized','failed')),
 created_at timestamptz not null default clock_timestamp(),
 expires_at timestamptz not null,
 check(expires_at>created_at and expires_at<=created_at+interval '11 minutes'),
 check((status='pending')=(state_hash is not null and pkce_verifier is not null)),
 check(status='pending' or (state_hash is null and pkce_verifier is null))
);
alter table public.erp_incoming_auth_attempts enable row level security;
revoke all on public.erp_incoming_auth_attempts from public,anon,authenticated,service_role;
create index incoming_auth_company_idx on public.erp_incoming_auth_attempts(company_id,created_at desc);
create function public.erp_incoming_auth_start(p_company integer,p_user uuid,p_id uuid,p_tin text,p_hash text,p_verifier text) returns boolean language plpgsql security invoker set search_path=pg_catalog as $$
begin
 if not public.erp_incoming_onboarding_enabled() or not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id join public.erp_company c on c.id=a.company_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin' and c.trn ~ '^1[0-9]{12}03$' and left(c.trn,10)=p_tin) then return false;end if;
 perform pg_advisory_xact_lock(16717,p_company);
 if exists(select 1 from public.erp_incoming_grants where company_id=p_company) or exists(select 1 from public.erp_incoming_auth_attempts where company_id=p_company and status in ('pending','exchanging') and expires_at>clock_timestamp()) then return false;end if;
 insert into public.erp_incoming_auth_attempts(id,company_id,initiator,expected_tin,external_id,state_hash,pkce_verifier,expires_at) values(p_id,p_company,p_user,p_tin,'almaskan-inbound-'||p_id::text,p_hash,p_verifier,clock_timestamp()+interval '10 minutes');
 return true;
end $$;
revoke all on function public.erp_incoming_auth_start(integer,uuid,uuid,text,text,text) from public,anon,authenticated,service_role;
create function public.erp_incoming_auth_claim(p_hash text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare r public.erp_incoming_auth_attempts%rowtype;
begin
 if not public.erp_incoming_onboarding_enabled() then return null;end if;
 select * into r from public.erp_incoming_auth_attempts where state_hash=p_hash and status='pending' and expires_at>clock_timestamp() for update;
 if not found then return null;end if;
 update public.erp_incoming_auth_attempts set status='exchanging',state_hash=null,pkce_verifier=null where id=r.id;
 return jsonb_build_object('attempt_id',r.id,'company_id',r.company_id,'initiator',r.initiator,'expected_tin',r.expected_tin,'external_id',r.external_id,'pkce_verifier',r.pkce_verifier,'requested_mode','incoming');
end $$;
revoke all on function public.erp_incoming_auth_claim(text) from public,anon,authenticated,service_role;
create function public.erp_incoming_auth_finish(p_id uuid,p_ok boolean,p_taxpayer text,p_grant text,p_tin text,p_scopes text[]) returns boolean language plpgsql security invoker set search_path=pg_catalog as $$
declare r public.erp_incoming_auth_attempts%rowtype;
begin
 select * into r from public.erp_incoming_auth_attempts where id=p_id and status='exchanging' for update;
 if not found then return false;end if;
 if p_ok is distinct from true or not public.erp_incoming_onboarding_enabled() or r.expires_at<=clock_timestamp() or p_tin is distinct from r.expected_tin or p_scopes is distinct from array['inbound:read','invoices:read','taxpayer:read']
 or not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id join public.erp_company c on c.id=a.company_id where a.company_id=r.company_id and a.user_id=r.initiator and m.active and m.role='admin' and c.trn ~ '^1[0-9]{12}03$' and left(c.trn,10)=p_tin)
 or coalesce(p_taxpayer,'') !~ '^txpay_[A-Za-z0-9_-]{1,100}$' or coalesce(p_grant,'') !~ '^tgr_[A-Za-z0-9_-]{1,100}$'
 or exists(select 1 from public.erp_wafeq_live_connections l where l.grant_id=p_grant) then
  update public.erp_incoming_auth_attempts set status='failed' where id=r.id;return false;
 end if;
 perform pg_advisory_xact_lock(16717,r.company_id);
 if exists(select 1 from public.erp_incoming_grants where company_id=r.company_id or grant_id=p_grant) then update public.erp_incoming_auth_attempts set status='failed' where id=r.id;return false;end if;
 insert into public.erp_incoming_grants(company_id,attempt_id,taxpayer_id,grant_id,tin,scopes,approved_by) values(r.company_id,r.id,p_taxpayer,p_grant,p_tin,p_scopes,r.initiator);
 update public.erp_incoming_auth_attempts set status='authorized' where id=r.id;return true;
end $$;
revoke all on function public.erp_incoming_auth_finish(uuid,boolean,text,text,text,text[]) from public,anon,authenticated,service_role;
grant select(company_id,status,expires_at,created_at) on public.erp_incoming_auth_attempts to service_role;
grant select(company_id,tin,revoked_at) on public.erp_incoming_grants to service_role;
grant select(company_id,enabled,last_status,last_checked_at,last_received,last_duplicates,last_attention) on public.erp_incoming_sync_jobs to service_role;
create function public.erp_incoming_setup_status(p_company integer,p_user uuid) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare state text; sync jsonb;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 select case when g.revoked_at is not null then 'revoked' when left(c.trn,10) is distinct from g.tin then 'identity_changed' else 'authorized' end into state from public.erp_incoming_grants g join public.erp_company c on c.id=g.company_id where g.company_id=p_company;
 if not found then select case when status in ('pending','exchanging') and expires_at>clock_timestamp() then status else 'retry' end into state from public.erp_incoming_auth_attempts where company_id=p_company order by created_at desc limit 1;end if;
 select jsonb_build_object('enabled',enabled,'last_status',last_status,'last_checked_at',last_checked_at,'last_received',last_received,'last_duplicates',last_duplicates,'last_attention',last_attention) into sync from public.erp_incoming_sync_jobs where company_id=p_company;
 return jsonb_build_object('company_id',p_company,'state',coalesce(state,'not_connected'),'auto_sync',coalesce(sync,jsonb_build_object('enabled',false)));
end $$;
revoke all on function public.erp_incoming_setup_status(integer,uuid) from public,anon,authenticated,service_role;
grant execute on function public.erp_incoming_setup_status(integer,uuid) to service_role;
commit;