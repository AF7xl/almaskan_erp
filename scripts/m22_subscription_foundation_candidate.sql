-- M22 subscription foundation: disposable CI candidate, not production migration.
-- No live payment provider, no automatic charges, no authorization changes.
begin;
create table erp_private.saas_subscription_periods (
 request_id uuid primary key,
 company_id integer not null references erp_private.tenant_onboarding_requests(company_id) on delete restrict,
 payment_reference text not null unique check(length(payment_reference) between 1 and 150),
 amount_fils bigint not null check(amount_fils=39900),
 currency text not null default 'AED' check(currency='AED'),
 starts_on date not null,
 ends_before date not null,
 recorded_at timestamptz not null default now(),
 check(ends_before=(starts_on+interval '1 month')::date),
 check(isfinite(starts_on) and isfinite(ends_before))
);
create index saas_subscription_period_company_dates
 on erp_private.saas_subscription_periods(company_id,starts_on,ends_before);
alter table erp_private.saas_subscription_periods enable row level security;
revoke all on erp_private.saas_subscription_periods from public,anon,authenticated,service_role;
-- The trusted operator must independently reconcile payment with its source.
-- This is not a payment verification endpoint. Reference denotes a unique
-- immutable payment identity, not card details, credentials or a bank statement.
create function erp_private.record_saas_paid_month(
 p_request uuid,p_company integer,p_reference text,p_amount_fils bigint,
 p_starts_on date
) returns date
language plpgsql security invoker set search_path=pg_catalog as $$
declare
 prior erp_private.saas_subscription_periods%rowtype;
 end_date date;
begin
 if current_user<>'postgres' then
   raise exception 'Operator authorization required' using errcode='42501';
 end if;
 p_reference:=btrim(coalesce(p_reference,''));
 if p_request is null or p_company is null or length(p_reference) not between 1 and 150
  or p_amount_fils is distinct from 39900::bigint or p_starts_on is null
  or not isfinite(p_starts_on) then
   raise exception 'Invalid subscription payment' using errcode='22023';
 end if;
 -- Serialize changes to a single tenant; unique request and payment reference
 -- additionally protect competing submissions across tenants.
 perform 1 from erp_private.tenant_onboarding_requests where company_id=p_company for update;
 if not found then raise exception 'Managed tenant required' using errcode='22023'; end if;
 select * into prior from erp_private.saas_subscription_periods where request_id=p_request;
 if found then
   if (prior.company_id,prior.payment_reference,prior.amount_fils,prior.starts_on)
    is distinct from (p_company,p_reference,p_amount_fils,p_starts_on) then
     raise exception 'Subscription request conflict' using errcode='23505';
   end if;
   return prior.ends_before;
 end if;
 end_date:=(p_starts_on+interval '1 month')::date;
 if exists(select 1 from erp_private.saas_subscription_periods
  where company_id=p_company and starts_on<end_date and ends_before>p_starts_on) then
   raise exception 'Subscription period overlaps existing payment' using errcode='22023';
 end if;
 insert into erp_private.saas_subscription_periods
 (request_id,company_id,payment_reference,amount_fils,starts_on,ends_before)
 values(p_request,p_company,p_reference,p_amount_fils,p_starts_on,end_date);
 return end_date;
end $$;
revoke all on function erp_private.record_saas_paid_month(uuid,integer,text,bigint,date)
 from public,anon,authenticated,service_role;

-- Operator-only as-of query; a future access gate must use the trusted server
-- date in Asia/Dubai, not a date supplied by a customer.
-- Unmanaged legacy tenants are not automatically classified as paid or exempt.
create function erp_private.saas_subscription_state(p_company integer,p_as_of date)
returns text language sql stable security invoker set search_path=pg_catalog as $$
 select case
  when current_user<>'postgres' or p_as_of is null or not isfinite(p_as_of) then 'unknown'
  when not exists(select 1 from erp_private.tenant_onboarding_requests where company_id=p_company)
    then 'unmanaged'
  when exists(select 1 from erp_private.saas_subscription_periods
    where company_id=p_company and starts_on<=p_as_of and ends_before>p_as_of) then 'active'
  when exists(select 1 from erp_private.saas_subscription_periods
    where company_id=p_company and starts_on>p_as_of) then 'scheduled'
  when exists(select 1 from erp_private.saas_subscription_periods where company_id=p_company)
    then 'expired'
  else 'unsubscribed'
 end
$$;
revoke all on function erp_private.saas_subscription_state(integer,date)
 from public,anon,authenticated,service_role;
commit;
