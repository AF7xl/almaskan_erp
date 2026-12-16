-- M23 read-only operations dashboard candidate. No customer-facing privilege changes.
begin;
create table erp_private.saas_operators (
 user_id uuid primary key references auth.users(id) on delete restrict,
 active boolean not null default true,
 enrolled_at timestamptz not null default now()
);
alter table erp_private.saas_operators enable row level security;
revoke all on erp_private.saas_operators from public,anon,authenticated,service_role;

-- A founder identity is deliberately separate from all ERP customer identities.
-- Enrollment is a trusted database operation, not a client endpoint.
create function erp_private.current_saas_operator()
returns boolean language plpgsql stable security definer set search_path=pg_catalog as $$
declare u uuid:=auth.uid();
begin
 if u is null or auth.jwt()->>'aal' is distinct from 'aal2' or not erp_private.saas_identity_session() then return false;end if;
 return exists(select 1 from erp_private.saas_operators o join auth.users a on a.id=o.user_id
 where o.user_id=u and o.active and a.email_confirmed_at is not null
 and not coalesce(a.is_anonymous,false)
 and exists(select 1 from auth.mfa_factors f where f.user_id=u and f.status='verified')
 and not exists(select 1 from public.erp_members m where m.user_id=u)
 and not exists(select 1 from public.erp_company_access ca where ca.user_id=u)
 and not exists(select 1 from erp_private.project_viewer_members v where v.user_id=u));
end $$;
revoke all on function erp_private.current_saas_operator() from public,anon,authenticated,service_role;

-- Prevent accidental reuse of an operator identity as an ordinary ERP member.
do $patch$
declare d text; anchor text;
begin
 d:=pg_get_functiondef('erp_private.provision_erp_tenant(uuid,uuid,text,text,text)'::regprocedure);
 anchor:='if exists(select 1 from erp_private.project_viewer_members where user_id=p_owner)';
 if position(anchor in d)=0 then raise exception 'Unexpected onboarding baseline';end if;
 execute replace(d,anchor,'if exists(select 1 from erp_private.saas_operators where user_id=p_owner) or exists(select 1 from erp_private.project_viewer_members where user_id=p_owner)');
 d:=pg_get_functiondef('erp_private.manage_erp_team_member(uuid,integer,uuid,uuid,text,integer,text)'::regprocedure);
 anchor:='if exists(select 1 from erp_private.project_viewer_members where user_id=p_target)';
 if position(anchor in d)=0 then raise exception 'Unexpected team baseline';end if;
 execute replace(d,anchor,'if exists(select 1 from erp_private.saas_operators where user_id=p_target) or exists(select 1 from erp_private.project_viewer_members where user_id=p_target)');
 d:=pg_get_functiondef('erp_private.manage_project_viewer(uuid,integer,uuid,uuid,text,integer,text)'::regprocedure);
 anchor:='if exists(select 1 from public.erp_members where user_id=p_target)';
 if position(anchor in d)=0 then raise exception 'Unexpected viewer baseline';end if;
 execute replace(d,anchor,'if exists(select 1 from erp_private.saas_operators where user_id=p_target) or exists(select 1 from public.erp_members where user_id=p_target)');
end $patch$;

-- Aggregate only SaaS-managed companies. No financial transaction details,
-- personal emails, document contents, banking details or payment references.
create function erp_private.saas_operations_overview()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare today date:=(statement_timestamp() at time zone 'Asia/Dubai')::date;
 result jsonb;
begin
 if not erp_private.current_saas_operator() then return null;end if;
 with records as (
 select c.id,c.legal_name,erp_private.saas_entitlement(c.id,today)->>'state' as state,
 erp_private.saas_entitlement(c.id,today)->>'access_ends_before' as access_ends_before,
 (select count(*) from public.erp_members m where m.company_id=c.id and m.active)
 + (select count(*) from erp_private.project_viewer_members v where v.company_id=c.id and v.active) as active_members
 ,coalesce((select max(h.revision) from erp_private.saas_billing_hold_events h where h.company_id=c.id),0) as hold_revision
 from public.erp_company c join erp_private.tenant_onboarding_requests o on o.company_id=c.id
 ), summary as (
 select count(*) as total_companies,count(*) filter(where state='active') as paid_active,
 count(*) filter(where state='trial') as trials,count(*) filter(where state='grace') as grace,
 count(*) filter(where state='billing_review') as billing_review,
 count(*) filter(where state='expired') as expired
 from records
 ), listed as (select * from records order by id limit 100)
 select jsonb_build_object('as_of',today,'summary',to_jsonb(summary),
 'companies',(select coalesce(jsonb_agg(to_jsonb(l) order by l.id),'[]'::jsonb) from listed l),
 'list_limit',100,'currency','AED','monthly_price_fils',39900,
 'recorded_paid_periods_fils',(select coalesce(sum(amount_fils),0) from erp_private.saas_subscription_periods),
 'active_plan_value_fils',summary.paid_active*39900)
 into result from summary;
 return result;
end $$;
revoke all on function erp_private.saas_operations_overview() from public,anon,authenticated,service_role;
grant execute on function erp_private.saas_operations_overview() to authenticated;
create function public.erp_saas_operations_overview()
returns jsonb language sql stable security invoker set search_path=pg_catalog
return erp_private.saas_operations_overview();
revoke all on function public.erp_saas_operations_overview() from public,anon,authenticated,service_role;
grant execute on function public.erp_saas_operations_overview() to authenticated;
-- Operator actions are separately audited. No payment recording or provider
-- side effect from this UI; manual payment reconciliation remains restricted.
create table erp_private.saas_operator_commands(
 request_id uuid primary key, actor uuid not null references erp_private.saas_operators(user_id),
 company_id integer not null references erp_private.tenant_onboarding_requests(company_id),
 action text not null check(action in ('start_trial','hold','release_hold')),
 expected_revision integer not null, reason text not null, evidence_reference text not null,
 result jsonb not null, created_at timestamptz not null default now()
);
alter table erp_private.saas_operator_commands enable row level security;
revoke all on erp_private.saas_operator_commands from public,anon,authenticated,service_role;
create function erp_private.saas_operator_command(
 p_request uuid,p_company integer,p_action text,p_revision integer,p_reason text,p_reference text
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $operator$
declare actor_id uuid:=auth.uid(); prior erp_private.saas_operator_commands%rowtype;
 response jsonb; rev integer; trial_end date;
begin
 if not erp_private.current_saas_operator() then raise exception 'Operator authorization required' using errcode='42501';end if;
 -- Serialize enrollment changes and commands for the actor.
 perform 1 from erp_private.saas_operators where user_id=actor_id and active for update;
 if not found or not erp_private.current_saas_operator() then raise exception 'Operator authorization required' using errcode='42501';end if;
 p_reference:=btrim(coalesce(p_reference,''));
 if p_request is null or p_company is null or p_revision is null or p_revision<0
 or p_action is null or p_action not in ('start_trial','hold','release_hold')
 or p_reason is null or length(p_reference) not between 1 and 150 then
 raise exception 'Invalid operation' using errcode='22023';end if;
 perform 1 from erp_private.tenant_onboarding_requests where company_id=p_company for update;
 if not found then raise exception 'Managed tenant required' using errcode='22023';end if;
 select * into prior from erp_private.saas_operator_commands where request_id=p_request;
 if found then
  if (prior.actor,prior.company_id,prior.action,prior.expected_revision,prior.reason,prior.evidence_reference)
  is distinct from (actor_id,p_company,p_action,p_revision,p_reason,p_reference) then
   raise exception 'Conflicting operation replay' using errcode='23505';end if;
  return prior.result;
 end if;
 if p_action='start_trial' then
   if p_revision<>0 or p_reason<>'approved_trial' or
   erp_private.saas_entitlement(p_company,(statement_timestamp() at time zone 'Asia/Dubai')::date)->>'state' is distinct from 'unsubscribed' then
    raise exception 'Trial not available' using errcode='22023';end if;
   trial_end:=erp_private.start_saas_trial(p_request,p_company);
   response:=jsonb_build_object('trial_ends_before',trial_end);
 else
   rev:=erp_private.set_saas_billing_hold(p_request,p_company,p_revision,p_action='hold',p_reason,p_reference);
   response:=jsonb_build_object('hold_revision',rev);
 end if;
 insert into erp_private.saas_operator_commands(request_id,actor,company_id,action,expected_revision,reason,evidence_reference,result)
 values(p_request,actor_id,p_company,p_action,p_revision,p_reason,p_reference,response);
 return response;
end $operator$;
revoke all on function erp_private.saas_operator_command(uuid,integer,text,integer,text,text) from public,anon,authenticated,service_role;
grant execute on function erp_private.saas_operator_command(uuid,integer,text,integer,text,text) to authenticated;
create function public.erp_saas_operator_command(
 p_request uuid,p_company integer,p_action text,p_revision integer,p_reason text,p_reference text
) returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.saas_operator_command(p_request,p_company,p_action,p_revision,p_reason,p_reference);
revoke all on function public.erp_saas_operator_command(uuid,integer,text,integer,text,text) from public,anon,authenticated,service_role;
grant execute on function public.erp_saas_operator_command(uuid,integer,text,integer,text,text) to authenticated;
commit;
