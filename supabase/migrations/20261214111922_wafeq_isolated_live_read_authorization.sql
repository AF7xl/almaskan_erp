begin;
create table public.erp_wafeq_live_connections(
 company_id integer primary key references public.erp_company(id),
 attempt_id uuid not null unique,
 initiator uuid not null,
 expected_tin text not null check(expected_tin ~ '^1[0-9]{9}$'),
 external_id text not null unique check(external_id like 'almaskan-live-%'),
 state_hash text unique check(state_hash ~ '^[a-f0-9]{64}$'),
 pkce_verifier text check(pkce_verifier ~ '^[A-Za-z0-9_-]{43,128}$'),
 status text not null check(status in ('pending','exchanging','authorized','failed')),
 expires_at timestamptz not null,
 taxpayer_id text unique check(taxpayer_id ~ '^txpay_[A-Za-z0-9_-]{1,100}$'),
 grant_id text unique check(grant_id ~ '^tgr_[A-Za-z0-9_-]{1,100}$'),
 tin text check(tin=expected_tin),
 updated_at timestamptz not null default now(),
 check((status='pending')=(state_hash is not null and pkce_verifier is not null)),
 check(status='pending' or (state_hash is null and pkce_verifier is null)),
 check((status='authorized')=(taxpayer_id is not null and grant_id is not null and tin is not null)),
 check(status='authorized' or (taxpayer_id is null and grant_id is null and tin is null))
);
alter table public.erp_wafeq_live_connections enable row level security;
revoke all on public.erp_wafeq_live_connections from public,anon,authenticated,service_role;
grant select,insert,update on public.erp_wafeq_live_connections to service_role;
commit;
