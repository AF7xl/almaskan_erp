-- M21 limited employee role; signed-token integration run 49590865106 passed.
-- No ERP table or Storage grants for this role.
-- Only the operator may approve access after independently verifying owner consent.
begin;
create table erp_private.project_viewer_members (
 user_id uuid primary key references auth.users(id) on delete restrict,
 company_id integer not null references erp_private.tenant_onboarding_requests(company_id) on delete restrict,
 display_name text not null check(length(display_name) between 1 and 150),
 active boolean not null default true,
 revision integer not null default 1 check(revision>0)
);
create table erp_private.project_viewer_commands (
 request_id uuid primary key,
 company_id integer not null references erp_private.tenant_onboarding_requests(company_id),
 approving_owner uuid not null,
 target_id uuid not null references erp_private.project_viewer_members(user_id),
 action text not null check(action in ('add','suspend','reactivate')),
 expected_revision integer not null,
 display_name text not null,
 result_revision integer not null,
 created_at timestamptz not null default now()
);
alter table erp_private.project_viewer_members enable row level security;
alter table erp_private.project_viewer_commands enable row level security;
revoke all on erp_private.project_viewer_members,erp_private.project_viewer_commands from public,anon,authenticated,service_role;

create function erp_private.manage_project_viewer(
 p_request uuid,p_company integer,p_owner uuid,p_target uuid,
 p_action text,p_revision integer,p_name text default ''
) returns integer language plpgsql security invoker set search_path=pg_catalog as $$
declare prior erp_private.project_viewer_commands%rowtype;
 current_member erp_private.project_viewer_members%rowtype;
 next_revision integer;
begin
 if current_user<>'postgres' then raise exception 'Operator required' using errcode='42501';end if;
 p_name:=btrim(coalesce(p_name,''));
 if p_request is null or p_company is null or p_owner is null or p_target is null
 or p_owner=p_target or p_action is null or p_action not in ('add','suspend','reactivate')
 or p_revision is null or (p_action='add' and (p_revision<>0 or length(p_name) not between 1 and 150))
 or (p_action<>'add' and (p_revision<1 or p_name<>'')) then
   raise exception 'Invalid viewer command' using errcode='22023';
 end if;
 lock table public.erp_company in share row exclusive mode;
 select * into prior from erp_private.project_viewer_commands where request_id=p_request;
 if found then
  if (prior.company_id,prior.approving_owner,prior.target_id,prior.action,prior.expected_revision,prior.display_name)
   is distinct from (p_company,p_owner,p_target,p_action,p_revision,p_name) then
   raise exception 'Viewer request conflict' using errcode='23505';end if;
  return prior.result_revision;
 end if;
 if not exists(select 1 from erp_private.tenant_onboarding_requests o
 join public.erp_members m on m.user_id=o.owner_id and m.company_id=o.company_id
 join public.erp_company_access a on a.user_id=m.user_id and a.company_id=o.company_id
 join auth.users u on u.id=m.user_id
 where o.company_id=p_company and o.owner_id=p_owner and m.active and m.role='admin'
 and u.email_confirmed_at is not null and u.deleted_at is null and not coalesce(u.is_anonymous,false)
 and (u.banned_until is null or u.banned_until<=statement_timestamp())) then
 raise exception 'Verified active owner required' using errcode='42501';end if;
 if exists(select 1 from public.erp_members where user_id=p_target)
 or exists(select 1 from public.erp_company_access where user_id=p_target) then
 raise exception 'Existing ERP identity requires review' using errcode='23505';end if;
 if p_action in ('add','reactivate') then
  perform 1 from auth.users where id=p_target and email_confirmed_at is not null
   and deleted_at is null and not coalesce(is_anonymous,false)
   and (banned_until is null or banned_until<=statement_timestamp()) for update;
  if not found then raise exception 'Verified account required' using errcode='22023';end if;
 end if;
 if p_action='add' then
  insert into erp_private.project_viewer_members(user_id,company_id,display_name) values(p_target,p_company,p_name);
  next_revision:=1;
 else
  select * into current_member from erp_private.project_viewer_members where user_id=p_target and company_id=p_company for update;
  if not found or current_member.revision<>p_revision or current_member.active is distinct from (p_action='suspend') then
   raise exception 'Stale viewer command' using errcode='22023';end if;
  insert into erp_private.mfa_session_cutoffs(user_id,revoked_before) values(p_target,clock_timestamp())
  on conflict(user_id) do update set revoked_before=greatest(mfa_session_cutoffs.revoked_before,excluded.revoked_before);
  update erp_private.project_viewer_members set active=(p_action='reactivate'),revision=revision+1 where user_id=p_target returning revision into next_revision;
 end if;
 insert into erp_private.project_viewer_commands values(p_request,p_company,p_owner,p_target,p_action,p_revision,p_name,next_revision,now());
 return next_revision;
end $$;
revoke all on function erp_private.manage_project_viewer(uuid,integer,uuid,uuid,text,integer,text) from public,anon,authenticated,service_role;

-- Prevent ordinary operator onboarding functions from accidentally escalating
-- a limited identity. The same company allocation lock serializes both paths.
do $patch$
declare d text; anchor text;
begin
 d:=pg_get_functiondef('erp_private.provision_erp_tenant(uuid,uuid,text,text,text)'::regprocedure);
 anchor:='if exists(select 1 from public.erp_members where user_id=p_owner)';
 if position(anchor in d)=0 then raise exception 'Unexpected onboarding baseline';end if;
 execute replace(d,anchor,'if exists(select 1 from erp_private.project_viewer_members where user_id=p_owner) or exists(select 1 from public.erp_members where user_id=p_owner)');
 d:=pg_get_functiondef('erp_private.manage_erp_team_member(uuid,integer,uuid,uuid,text,integer,text)'::regprocedure);
 anchor:='if exists(select 1 from public.erp_members where user_id=p_target)';
 if position(anchor in d)=0 then raise exception 'Unexpected team baseline';end if;
 execute replace(d,anchor,'if exists(select 1 from erp_private.project_viewer_members where user_id=p_target) or exists(select 1 from public.erp_members where user_id=p_target)');
end $patch$;

-- Dedicated narrow read endpoint. No caller-supplied tenant, row ID or
-- selected fields. No direct financial, customer, documents or write access.
create function erp_private.my_project_viewer_workspace()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare u uuid:=auth.uid(); m erp_private.project_viewer_members%rowtype; ent jsonb; rows jsonb;
begin
 if u is null or not erp_private.saas_identity_session() then return null;end if;
 select * into m from erp_private.project_viewer_members where user_id=u and active;
 if not found or exists(select 1 from public.erp_members where user_id=u)
 or exists(select 1 from public.erp_company_access where user_id=u) then return null;end if;
 ent:=erp_private.saas_entitlement(m.company_id,(statement_timestamp() at time zone 'Asia/Dubai')::date);
 if not coalesce(ent->>'state' in ('trial','active','grace'),false) then
  return jsonb_build_object('state','restricted','projects','[]'::jsonb);end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.project_number,x.name),'[]'::jsonb) into rows
 from (select p.project_number,p.name,p.status from public.erp_projects p
 where p.company_id=m.company_id and not exists(select 1 from public.erp_record_removals r
 where r.company_id=p.company_id and r.entity='erp_projects' and r.record_id=p.id)
 order by p.project_number,p.id limit 500) x;
 return jsonb_build_object('state','active','display_name',m.display_name,'projects',rows);
end $$;
revoke all on function erp_private.my_project_viewer_workspace() from public,anon,authenticated,service_role;
grant execute on function erp_private.my_project_viewer_workspace() to authenticated;
create function public.erp_my_project_viewer_workspace()
returns jsonb language sql stable security invoker set search_path=pg_catalog
return erp_private.my_project_viewer_workspace();
revoke all on function public.erp_my_project_viewer_workspace() from public,anon,authenticated,service_role;
grant execute on function public.erp_my_project_viewer_workspace() to authenticated;
commit;
