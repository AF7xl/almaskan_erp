begin;
-- Sandbox authorization metadata only: no access/refresh tokens, no invoice data.
create table public.erp_wafeq_sandbox_connections (
 company_id integer primary key references public.erp_company(id) on delete restrict,
 attempt_id uuid not null unique,
 initiator uuid not null references auth.users(id) on delete restrict,
 state_hash text unique check(state_hash is null or state_hash ~ '^[0-9a-f]{64}$'),
 pkce_verifier text check(pkce_verifier is null or pkce_verifier ~ '^[A-Za-z0-9_-]{43,128}$'),
 external_id text not null unique check(length(external_id) between 1 and 128),
 status text not null check(status in ('pending','exchanging','authorized','failed')),
 expires_at timestamptz not null,
 taxpayer_id text unique check(taxpayer_id is null or taxpayer_id ~ '^txpay_[A-Za-z0-9_-]+$'),
 grant_id text unique check(grant_id is null or grant_id ~ '^tgr_[A-Za-z0-9_-]+$'),
 tin text check(tin is null or tin ~ '^1[0-9]{9}$'),
 updated_at timestamptz not null default now(),
 check((status='pending' and state_hash is not null and pkce_verifier is not null) or (status<>'pending' and state_hash is null and pkce_verifier is null)),
 check((status='authorized' and taxpayer_id is not null and grant_id is not null and tin is not null) or (status<>'authorized' and taxpayer_id is null and grant_id is null and tin is null))
);
alter table public.erp_wafeq_sandbox_connections enable row level security;
revoke all on public.erp_wafeq_sandbox_connections from public,anon,authenticated;
grant select,insert,update,delete on public.erp_wafeq_sandbox_connections to service_role;
commit;