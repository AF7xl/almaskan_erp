begin;
alter table public.erp_wafeq_sandbox_connections
 add column approved_scopes text[] not null default array['invoices:read']::text[],
 add column upgrade_attempt_id uuid unique,
 add column upgrade_initiator uuid references auth.users(id) on delete restrict,
 add column upgrade_state_hash text unique check(upgrade_state_hash is null or upgrade_state_hash ~ '^[0-9a-f]{64}$'),
 add column upgrade_verifier text check(upgrade_verifier is null or upgrade_verifier ~ '^[A-Za-z0-9_-]{43,128}$'),
 add column upgrade_expires_at timestamptz,
 add column upgrade_status text check(upgrade_status in ('pending','exchanging','failed')),
 add constraint wafeq_sandbox_scope_allowlist check(approved_scopes @> array['invoices:read']::text[] and approved_scopes <@ array['invoices:read','invoices:write']::text[]),
 add constraint wafeq_sandbox_upgrade_consistency check(
   (upgrade_status is null and upgrade_attempt_id is null and upgrade_initiator is null and upgrade_state_hash is null and upgrade_verifier is null and upgrade_expires_at is null)
   or (status='authorized' and upgrade_status is not null and upgrade_attempt_id is not null and upgrade_initiator is not null and upgrade_expires_at is not null and
     ((upgrade_status='pending' and upgrade_state_hash is not null and upgrade_verifier is not null) or (upgrade_status in ('exchanging','failed') and upgrade_state_hash is null and upgrade_verifier is null)))
 );
commit;