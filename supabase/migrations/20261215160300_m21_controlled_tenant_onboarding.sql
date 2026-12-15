-- M21 founder-managed onboarding foundation; local integration run 49574449085 passed.
-- No public sign-up, automatic billing or user creation. Trusted DB operator only.
begin;
create table erp_private.tenant_onboarding_requests (
 request_id uuid primary key,
 owner_id uuid not null unique,
 company_id integer not null unique references public.erp_company(id) on delete restrict,
 initial_legal_name text not null,
 initial_short_name text not null,
 initial_owner_name text not null,
 created_at timestamptz not null default now()
);
alter table erp_private.tenant_onboarding_requests enable row level security;
revoke all on erp_private.tenant_onboarding_requests from public, anon, authenticated, service_role;

-- Trusted DB operator only. This invoker function is not exposed through REST.
-- The Auth account must already be verified by the separate trusted invite flow.
create function erp_private.provision_erp_tenant(
 p_request uuid, p_owner uuid, p_legal text, p_short text, p_owner_name text
) returns integer
language plpgsql security invoker set search_path=pg_catalog as $$
declare
 previous erp_private.tenant_onboarding_requests%rowtype;
 new_id integer;
begin
 if current_user <> 'postgres' then
   raise exception 'Operator authorization required' using errcode='42501';
 end if;
 if p_request is null or p_owner is null
    or coalesce(length(btrim(p_legal)),0) not between 1 and 250
    or coalesce(length(btrim(p_short)),0) not between 1 and 100
    or coalesce(length(btrim(p_owner_name)),0) not between 1 and 150 then
   raise exception 'Invalid onboarding details' using errcode='22023';
 end if;
 p_legal:=btrim(p_legal); p_short:=btrim(p_short); p_owner_name:=btrim(p_owner_name);
 -- Serialize allocation even against ordinary company INSERTs.
 lock table public.erp_company in share row exclusive mode;
 select * into previous from erp_private.tenant_onboarding_requests
 where request_id=p_request;
 if found then
   if previous.owner_id is distinct from p_owner
      or previous.initial_legal_name is distinct from p_legal
      or previous.initial_short_name is distinct from p_short
      or previous.initial_owner_name is distinct from p_owner_name then
     raise exception 'Onboarding request conflict' using errcode='23505';
   end if;
   -- Retries never modify a company, reactivate a member, or change access.
   return previous.company_id;
 end if;
 -- A pre-existing administrator is not silently moved or granted another tenant.
 if exists(select 1 from public.erp_members where user_id=p_owner)
    or exists(select 1 from erp_private.tenant_onboarding_requests where owner_id=p_owner) then
   raise exception 'Existing ERP identity requires separate review' using errcode='23505';
 end if;
 perform 1 from auth.users
 where id=p_owner and email_confirmed_at is not null and deleted_at is null
 and not coalesce(is_anonymous,false)
 and (banned_until is null or banned_until<=statement_timestamp())
 for update;
 if not found then
   raise exception 'Verified owner account required' using errcode='22023';
 end if;
 select coalesce(max(id),0)+1 into new_id from public.erp_company;
 if new_id not between 1 and 999999999 then
   raise exception 'Company capacity exceeded' using errcode='22003';
 end if;
 insert into public.erp_company(id,legal_name,short_name) values(new_id,p_legal,p_short);
 insert into public.erp_members(user_id,company_id,display_name,role,active)
 values(p_owner,new_id,p_owner_name,'admin',true);
 insert into public.erp_company_access(user_id,company_id) values(p_owner,new_id);
 insert into erp_private.tenant_onboarding_requests
 (request_id,owner_id,company_id,initial_legal_name,initial_short_name,initial_owner_name)
 values(p_request,p_owner,new_id,p_legal,p_short,p_owner_name);
 return new_id;
end $$;
revoke all on function erp_private.provision_erp_tenant(uuid,uuid,text,text,text)
 from public, anon, authenticated, service_role;
commit;
