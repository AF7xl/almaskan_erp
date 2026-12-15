-- M21 controlled team lifecycle; disposable integration run 49584279332 passed.
-- A trusted operator verifies a company's owner approval out of band and
-- completes Auth invitation verification before granting ERP access.
-- No customer-facing privileged endpoint; admin-only ERP role for now.
begin;
create table erp_private.tenant_team_members (
 user_id uuid primary key references public.erp_members(user_id) on delete restrict,
 company_id integer not null references erp_private.tenant_onboarding_requests(company_id) on delete restrict,
 revision integer not null default 1 check(revision>0)
);
create table erp_private.tenant_team_commands (
 request_id uuid primary key,
 company_id integer not null references erp_private.tenant_onboarding_requests(company_id) on delete restrict,
 approving_owner uuid not null,
 target_id uuid not null,
 action text not null check(action in ('add','suspend','reactivate')),
 expected_revision integer not null,
 member_name text not null,
 result_revision integer not null,
 created_at timestamptz not null default now()
);
alter table erp_private.tenant_team_members enable row level security;
alter table erp_private.tenant_team_commands enable row level security;
revoke all on erp_private.tenant_team_members,erp_private.tenant_team_commands from public,anon,authenticated,service_role;

create function erp_private.manage_erp_team_member(
 p_request uuid,p_company integer,p_owner uuid,p_target uuid,
 p_action text,p_revision integer,p_name text default ''
) returns integer
language plpgsql security invoker set search_path=pg_catalog as $$
declare
 prior erp_private.tenant_team_commands%rowtype;
 managed erp_private.tenant_team_members%rowtype;
 next_revision integer;
begin
 if current_user <> 'postgres' then
   raise exception 'Operator authorization required' using errcode='42501';
 end if;
 if p_request is null or p_company is null or p_owner is null or p_target is null
    or p_target=p_owner or p_action is null or p_action not in ('add','suspend','reactivate')
    or p_revision is null or p_revision<0 then
   raise exception 'Invalid team command' using errcode='22023';
 end if;
 p_name:=btrim(coalesce(p_name,''));
 if (p_action='add' and (p_revision<>0 or length(p_name) not between 1 and 150))
    or (p_action<>'add' and (p_revision<1 or p_name<>'')) then
   raise exception 'Invalid team command details' using errcode='22023';
 end if;
 -- Same serialization order as provisioning. Initial ten-company operation.
 lock table public.erp_company in share row exclusive mode;
 select * into prior from erp_private.tenant_team_commands where request_id=p_request;
 if found then
   if (prior.company_id,prior.approving_owner,prior.target_id,prior.action,
       prior.expected_revision,prior.member_name) is distinct from
      (p_company,p_owner,p_target,p_action,p_revision,p_name) then
     raise exception 'Team request conflict' using errcode='23505';
   end if;
   return prior.result_revision;
 end if;
 if not exists(select 1 from erp_private.tenant_onboarding_requests o
   join public.erp_members m on m.user_id=o.owner_id and m.company_id=o.company_id
   join public.erp_company_access a on a.user_id=m.user_id and a.company_id=o.company_id
   join auth.users u on u.id=m.user_id
   where o.company_id=p_company and o.owner_id=p_owner and m.active and m.role='admin'
   and u.email_confirmed_at is not null and u.deleted_at is null
   and not coalesce(u.is_anonymous,false)
   and (u.banned_until is null or u.banned_until<=statement_timestamp())) then
   raise exception 'Verified active tenant owner required' using errcode='42501';
 end if;
 if p_action='add' then
   if exists(select 1 from public.erp_members where user_id=p_target) then
     raise exception 'Existing ERP identity requires separate review' using errcode='23505';
   end if;
   perform 1 from auth.users where id=p_target and email_confirmed_at is not null
    and deleted_at is null and not coalesce(is_anonymous,false)
    and (banned_until is null or banned_until<=statement_timestamp()) for update;
   if not found then raise exception 'Verified team account required' using errcode='22023'; end if;
   insert into public.erp_members(user_id,company_id,display_name,role,active)
    values(p_target,p_company,p_name,'admin',true);
   insert into public.erp_company_access(user_id,company_id) values(p_target,p_company);
   insert into erp_private.tenant_team_members(user_id,company_id) values(p_target,p_company);
   next_revision:=1;
 else
   select * into managed from erp_private.tenant_team_members
    where user_id=p_target and company_id=p_company for update;
   if not found or managed.revision<>p_revision then
     raise exception 'Unknown team member or stale revision' using errcode='22023';
   end if;
   if not exists(select 1 from public.erp_members m where m.user_id=p_target
    and m.company_id=p_company and m.role='admin' and m.active=(p_action='suspend'))
    or not exists(select 1 from public.erp_company_access a where a.user_id=p_target and a.company_id=p_company)
    or exists(select 1 from public.erp_company_access a where a.user_id=p_target and a.company_id<>p_company) then
     raise exception 'Unexpected team membership state' using errcode='22023';
   end if;
   if p_action='reactivate' then
     perform 1 from auth.users where id=p_target and email_confirmed_at is not null
       and deleted_at is null and not coalesce(is_anonymous,false)
       and (banned_until is null or banned_until<=statement_timestamp()) for update;
     if not found then raise exception 'Verified team account required' using errcode='22023'; end if;
   end if;
   -- Old tokens must stay blocked even when the account is reactivated.
   insert into erp_private.mfa_session_cutoffs(user_id,revoked_before)
    values(p_target,clock_timestamp()) on conflict(user_id) do update
    set revoked_before=greatest(mfa_session_cutoffs.revoked_before,excluded.revoked_before);
   update public.erp_members set active=(p_action='reactivate') where user_id=p_target;
   update erp_private.tenant_team_members set revision=revision+1 where user_id=p_target
    returning revision into next_revision;
 end if;
 insert into erp_private.tenant_team_commands
  (request_id,company_id,approving_owner,target_id,action,expected_revision,member_name,result_revision)
  values(p_request,p_company,p_owner,p_target,p_action,p_revision,p_name,next_revision);
 return next_revision;
end $$;
revoke all on function erp_private.manage_erp_team_member(uuid,integer,uuid,uuid,text,integer,text)
 from public,anon,authenticated,service_role;
commit;
