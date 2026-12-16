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
 from public.erp_company c join erp_private.tenant_onboarding_requests o on o.company_id=c.id
 ), summary as (
 select count(*) as total_companies,count(*) filter(where state='active') as paid_active,
 count(*) filter(where state='trial') as trials,count(*) filter(where state='grace') as grace,
 count(*) filter(where state='billing_review') as billing_review,
 count(*) filter(where state='expired') as expired
 from records
 ), listed as (select * from records order by id limit 100)
 select jsonb_build_object('as_of',today,'summary',to_jsonb(summary),
 'companies',(select coalesce(jsonb_agg(to_jsonb(l) order by l.id),'[]'::jsonb) from listed),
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
commit;
