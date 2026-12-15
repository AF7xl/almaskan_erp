-- M22 entitlement foundation; local signed-token integration run 49586777818 passed.
-- Hosted commercial activation remains separately prohibited.
-- Proposed policy: one 14-day trial, then paid months with 7-day grace.
-- No financial data deletion. Offboarding/export requires a separate trusted process.
begin;
create table erp_private.saas_trials (
 company_id integer primary key references erp_private.tenant_onboarding_requests(company_id) on delete restrict,
 request_id uuid not null unique,
 starts_on date not null,
 ends_before date not null check(ends_before=starts_on+14),
 check(isfinite(starts_on) and isfinite(ends_before))
);
alter table erp_private.saas_trials enable row level security;
revoke all on erp_private.saas_trials from public,anon,authenticated,service_role;

create function erp_private.start_saas_trial(p_request uuid,p_company integer)
returns date language plpgsql security invoker set search_path=pg_catalog as $$
declare t erp_private.saas_trials%rowtype; today date:=(statement_timestamp() at time zone 'Asia/Dubai')::date;
begin
 if current_user<>'postgres' then raise exception 'Operator required' using errcode='42501'; end if;
 if p_request is null or p_company is null then raise exception 'Invalid trial' using errcode='22023';end if;
 perform 1 from erp_private.tenant_onboarding_requests where company_id=p_company for update;
 if not found then raise exception 'Managed tenant required' using errcode='22023';end if;
 select * into t from erp_private.saas_trials where company_id=p_company;
 if found then
   if t.request_id=p_request then return t.ends_before;end if;
   raise exception 'Trial already used' using errcode='23505';
 end if;
 if exists(select 1 from erp_private.saas_subscription_periods where company_id=p_company) then
   raise exception 'Paid subscription already recorded' using errcode='22023';
 end if;
 insert into erp_private.saas_trials values(p_company,p_request,today,today+14);
 return today+14;
end $$;
revoke all on function erp_private.start_saas_trial(uuid,integer) from public,anon,authenticated,service_role;

-- Internal as-of helper: no client-controlled date enters the authorization path.
create function erp_private.saas_entitlement(p_company integer,p_date date)
returns jsonb language plpgsql stable security invoker set search_path=pg_catalog as $$
declare state text; boundary date; paid_end date;
begin
 if p_date is null or not isfinite(p_date) or not exists(select 1 from erp_private.tenant_onboarding_requests where company_id=p_company) then
  return null;
 end if;
 select ends_before into boundary from erp_private.saas_subscription_periods
 where company_id=p_company and starts_on<=p_date and ends_before>p_date;
 if found then state:='active';
 else
  select max(ends_before) into paid_end from erp_private.saas_subscription_periods
   where company_id=p_company and ends_before<=p_date;
  if paid_end is not null and p_date<paid_end+7 then
    state:='grace'; boundary:=paid_end+7;
  else
    select ends_before into boundary from erp_private.saas_trials
     where company_id=p_company and starts_on<=p_date and ends_before>p_date;
    if found and paid_end is null then state:='trial';
    else
      boundary:=null;
      if paid_end is not null or exists(select 1 from erp_private.saas_trials where company_id=p_company and ends_before<=p_date) then state:='expired';
      elsif exists(select 1 from erp_private.saas_subscription_periods where company_id=p_company and starts_on>p_date) then state:='scheduled';
      else state:='unsubscribed';end if;
    end if;
  end if;
 end if;
 return jsonb_build_object('state',state,'access_ends_before',boundary,'amount_fils',39900,'currency','AED');
end $$;
revoke all on function erp_private.saas_entitlement(integer,date) from public,anon,authenticated,service_role;

-- Only managed single-company accounts are gated. If a managed account has
-- inconsistent or multiple company grants, fail closed pending operator review.
create function erp_private.saas_session_entitled(p_user uuid)
returns boolean language plpgsql stable security invoker set search_path=pg_catalog as $$
declare company integer; access_count bigint; current_state text;
begin
 if p_user is null then return false;end if;
 select m.company_id into company from public.erp_members m where m.user_id=p_user;
 if not exists(select 1 from erp_private.tenant_onboarding_requests where company_id=company)
 and not exists(select 1 from public.erp_company_access a join erp_private.tenant_onboarding_requests o on o.company_id=a.company_id where a.user_id=p_user) then return true;end if;
 select count(*) into access_count from public.erp_company_access where user_id=p_user;
 if access_count<>1 or not exists(select 1 from public.erp_company_access where user_id=p_user and company_id=company)
 or not exists(select 1 from public.erp_members where user_id=p_user and active and role='admin') then return false;end if;
 current_state:=erp_private.saas_entitlement(company,(statement_timestamp() at time zone 'Asia/Dubai')::date)->>'state';
 return coalesce(current_state in ('trial','active','grace'),false);
end $$;
revoke all on function erp_private.saas_session_entitled(uuid) from public,anon,authenticated,service_role;

-- Preserve the already-tested M18 identity check independently for a restricted
-- billing-status endpoint. Do not expose raw entitlement or arbitrary user IDs.
do $patch$
declare d text; live_def text;
begin
 d:=pg_get_functiondef('erp_private.current_erp_user_session()'::regprocedure);
 live_def:=pg_get_functiondef('erp_private.current_live_admin_session(integer)'::regprocedure);
 if position('return exists(select 1 from auth.sessions' in d)=0
 or position('return exists(' in live_def)=0
 or position('erp_private.mfa_session_cutoffs' in d)=0
 or position('erp_private.mfa_session_cutoffs' in live_def)=0
 or position('saas_session_entitled' in d)>0
 or position('saas_session_entitled' in live_def)>0 then raise exception 'Unexpected M18 session baseline';end if;
 execute replace(d,'FUNCTION erp_private.current_erp_user_session()','FUNCTION erp_private.saas_identity_session()');
 execute replace(d,'return exists(select 1 from auth.sessions','return erp_private.saas_session_entitled(u) and exists(select 1 from auth.sessions');
 execute replace(live_def,'return exists(','return erp_private.saas_session_entitled(u) and exists(');
end $patch$;
revoke all on function erp_private.saas_identity_session() from public,anon,authenticated,service_role;

create function erp_private.my_saas_subscription()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare u uuid:=auth.uid(); company integer;
begin
 if u is null or not erp_private.saas_identity_session() then return null;end if;
 select m.company_id into company from public.erp_members m
 join public.erp_company_access a on a.user_id=m.user_id and a.company_id=m.company_id
 join erp_private.tenant_onboarding_requests o on o.company_id=m.company_id
 where m.user_id=u and m.active and m.role='admin';
 if not found or (select count(*) from public.erp_company_access where user_id=u)<>1 then return null;end if;
 return erp_private.saas_entitlement(company,(statement_timestamp() at time zone 'Asia/Dubai')::date);
end $$;
revoke all on function erp_private.my_saas_subscription() from public,anon,authenticated,service_role;
grant execute on function erp_private.my_saas_subscription() to authenticated;
create function public.erp_my_subscription()
returns jsonb language sql stable security invoker set search_path=pg_catalog
return erp_private.my_saas_subscription();
revoke all on function public.erp_my_subscription() from public,anon,authenticated,service_role;
grant execute on function public.erp_my_subscription() to authenticated;
commit;
