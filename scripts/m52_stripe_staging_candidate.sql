-- M52 hosted sandbox candidate. Apply only to approved test project, after CI.
begin;
create table erp_private.stage_checkout (
 attempt uuid primary key default gen_random_uuid(),
 company_id integer not null unique references erp_private.tenant_onboarding_requests(company_id),
 owner_id uuid not null, plan text not null check(plan in ('standard','complete')),
 created_at timestamptz not null default now(),
 session_id text unique, customer_id text unique, subscription_id text unique,
 price_id text not null, amount_fils bigint not null check(amount_fils in (39900,44900)),
 check((plan='standard' and amount_fils=39900) or (plan='complete' and amount_fils=44900))
);
create table erp_private.stage_stripe_receipts (
 invoice_id text primary key, charge_id text unique not null, company_id integer not null references erp_private.stage_checkout(company_id),
 request_id uuid unique not null references erp_private.saas_subscription_periods(request_id),
 starts_on date not null, ends_before date not null
);
create table erp_private.stage_stripe_events (
 event_id text primary key, company_id integer not null references erp_private.stage_checkout(company_id),
 object_id text not null, kind text not null, received_at timestamptz not null default now()
);
alter table erp_private.stage_checkout enable row level security;
alter table erp_private.stage_stripe_receipts enable row level security;
alter table erp_private.stage_stripe_events enable row level security;
revoke all on erp_private.stage_checkout,erp_private.stage_stripe_receipts,erp_private.stage_stripe_events from public,anon,authenticated,service_role;
-- No customer can invoke this privileged command. The edge endpoint first
-- verifies the access token against Auth and selects server-owned prices.
create function erp_private.stage_stripe_command(p_action text,p_data jsonb)
 returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare a erp_private.stage_checkout%rowtype; c integer; u uuid; plan text;
 rev integer; held boolean; req uuid; start_date date; end_date date;
 previous erp_private.stage_stripe_receipts%rowtype;
 prior erp_private.stage_stripe_events%rowtype; reason text;
begin
 if p_action='prepare' then
   u:=(p_data->>'user')::uuid; plan:=p_data->>'plan';
   if plan is null or plan not in ('standard','complete') or coalesce(p_data->>'price','') !~ '^price_[A-Za-z0-9]+$' then raise exception 'Invalid plan';end if;
   select t.company_id into c from erp_private.tenant_onboarding_requests t
   join erp_private.registration_requests r on r.company_id=t.company_id and r.applicant=t.owner_id and r.state='approved'
   join auth.users au on au.id=t.owner_id and au.email_confirmed_at is not null and au.deleted_at is null and coalesce(au.is_anonymous,false)=false and (au.banned_until is null or au.banned_until<=now())
   join public.erp_members m on m.user_id=t.owner_id and m.active and m.role='admin'
   join public.erp_company_access ca on ca.user_id=t.owner_id and ca.company_id=t.company_id
   where t.owner_id=u;
   if not found then raise exception 'Not an approved company owner';end if;
   perform 1 from erp_private.tenant_onboarding_requests where company_id=c for update;
   if coalesce(erp_private.saas_entitlement(c,(now() at time zone 'Asia/Dubai')::date)->>'state','unknown') not in ('trial','complimentary','expired','unsubscribed') then raise exception 'Not eligible';end if;
   select * into a from erp_private.stage_checkout where company_id=c for update;
   if found then
     if a.plan is distinct from plan or a.price_id is distinct from p_data->>'price' or a.subscription_id is not null or a.created_at<now()-interval '23 hours' then raise exception 'Existing attempt requires review';end if;
     return to_jsonb(a);
   end if;
   insert into erp_private.stage_checkout(company_id,owner_id,plan,price_id,amount_fils)
   values(c,u,plan,p_data->>'price',case when plan='standard' then 39900 else 44900 end) returning * into a;
   return to_jsonb(a);
 elsif p_action='session' then
   select * into strict a from erp_private.stage_checkout where attempt=(p_data->>'attempt')::uuid for update;
   if coalesce(p_data->>'session','') !~ '^cs_test_[A-Za-z0-9]+$' or (a.session_id is not null and a.session_id<>p_data->>'session') then raise exception 'Conflicting session';end if;
   update erp_private.stage_checkout set session_id=p_data->>'session' where attempt=a.attempt;
   return '{}'::jsonb;
 elsif p_action='lookup' then
   select * into a from erp_private.stage_checkout where session_id=p_data->>'session' or subscription_id=p_data->>'subscription' or customer_id=p_data->>'customer';
   if not found then return null;end if;
   return to_jsonb(a);
 elsif p_action in ('payment','hold') then
   if coalesce(p_data->>'event','') !~ '^evt_[A-Za-z0-9]+$' or coalesce(p_data->>'object','')='' then raise exception 'Invalid event';end if;
   select company_id into strict c from erp_private.stage_checkout where attempt=(p_data->>'attempt')::uuid;
   perform 1 from erp_private.tenant_onboarding_requests where company_id=c for update;
   select * into strict a from erp_private.stage_checkout where company_id=c for update;
   select * into prior from erp_private.stage_stripe_events where event_id=p_data->>'event';
   if found then
     if (prior.company_id,prior.object_id,prior.kind) is distinct from (a.company_id,p_data->>'object',p_action) then raise exception 'Conflicting event';end if;
     return jsonb_build_object('status','duplicate');
   end if;
   if p_action='hold' then
     reason:=p_data->>'reason';
     if reason not in ('refund_review','dispute_review','payment_mismatch') then raise exception 'Invalid hold';end if;
     select revision,h.held into rev,held from erp_private.saas_billing_hold_events h where company_id=a.company_id order by revision desc limit 1;
     if not coalesce(held,false) then
       perform erp_private.set_saas_billing_hold(gen_random_uuid(),a.company_id,coalesce(rev,0),true,reason,'stripe-test:'||(p_data->>'event'));
     end if;
   else
     if p_data->>'session' is distinct from a.session_id or coalesce(p_data->>'customer','') !~ '^cus_[A-Za-z0-9]+$' or coalesce(p_data->>'subscription','') !~ '^sub_[A-Za-z0-9]+$'
       or (a.customer_id is not null and a.customer_id<>p_data->>'customer') or (a.subscription_id is not null and a.subscription_id<>p_data->>'subscription')
       or p_data->>'price' is distinct from a.price_id or (p_data->>'amount')::bigint is distinct from a.amount_fils or p_data->>'currency' is distinct from 'aed'
       or p_data->'livemode' is distinct from 'false'::jsonb or coalesce(p_data->>'object','') !~ '^in_[A-Za-z0-9]+$' or coalesce(p_data->>'charge','') !~ '^ch_[A-Za-z0-9]+$' then raise exception 'Payment binding mismatch';end if;
     start_date:=(p_data->>'start')::date; end_date:=(p_data->>'end')::date;
     if start_date is null or end_date is distinct from (start_date+interval '1 month')::date then raise exception 'Unsupported period';end if;
     if coalesce((select h.held from erp_private.saas_billing_hold_events h where company_id=a.company_id order by revision desc limit 1),false) then raise exception 'Billing hold';end if;
     select * into previous from erp_private.stage_stripe_receipts where invoice_id=p_data->>'object';
     if found then
       if (previous.company_id,previous.charge_id,previous.starts_on,previous.ends_before) is distinct from (a.company_id,p_data->>'charge',start_date,end_date) then raise exception 'Conflicting invoice';end if;
     else
       req:=gen_random_uuid();
       if erp_private.record_saas_paid_month(req,a.company_id,'stripe-test:'||(p_data->>'object'),39900,start_date) is distinct from end_date then raise exception 'Period mismatch';end if;
       if a.amount_fils=44900 then insert into erp_private.saas_complete_periods(request_id,addon_fils) values(req,5000);end if;
       insert into erp_private.stage_stripe_receipts values(p_data->>'object',p_data->>'charge',a.company_id,req,start_date,end_date);
     end if;
     update erp_private.stage_checkout set customer_id=p_data->>'customer',subscription_id=p_data->>'subscription' where attempt=a.attempt;
   end if;
   insert into erp_private.stage_stripe_events(event_id,company_id,object_id,kind) values(p_data->>'event',a.company_id,p_data->>'object',p_action);
   return jsonb_build_object('status','recorded');
 end if;
 raise exception 'Unknown command';
end $$;
revoke all on function erp_private.stage_stripe_command(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function erp_private.stage_stripe_command(text,jsonb) to service_role;
create function public.erp_stage_stripe_command(p_action text,p_data jsonb) returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.stage_stripe_command(p_action,p_data);
revoke all on function public.erp_stage_stripe_command(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.erp_stage_stripe_command(text,jsonb) to service_role;
-- A sandbox receipt may activate ERP Complete but never authorizes real e-invoice sending.
create or replace function erp_private.saas_entitlement(p_company integer,p_date date)
returns jsonb language plpgsql stable security invoker set search_path=pg_catalog as $$
declare base jsonb; grant_row erp_private.founder_access_events%rowtype;
begin
 base:=erp_private.saas_entitlement_without_hold(p_company,p_date);
 if base is null then return null;end if;
 base:=base||jsonb_build_object('company_id',p_company,'plan_code','standard','live_billing_eligible',false);
 if coalesce((select held from erp_private.saas_billing_hold_events where company_id=p_company order by revision desc limit 1),false) then
  return base||jsonb_build_object('state','billing_review','access_ends_before',null);
 end if;
 if base->>'state'='active' then
   if exists(select 1 from erp_private.saas_subscription_periods p
       join erp_private.saas_complete_periods a on a.request_id=p.request_id
       where p.company_id=p_company and p.starts_on<=p_date and p.ends_before>p_date) then
     return base||jsonb_build_object('plan_code','complete','amount_fils',44900,'live_billing_eligible',not exists(select 1 from erp_private.stage_stripe_receipts r where r.company_id=p_company and r.starts_on<=p_date and r.ends_before>p_date));
   end if;
   return base;
 end if;
 select * into grant_row from erp_private.founder_access_events where company_id=p_company and starts_on<=p_date order by revision desc limit 1;
 if found and grant_row.granted and (grant_row.ends_before is null or p_date<grant_row.ends_before) then
   return base||jsonb_build_object('state','complimentary','access_ends_before',grant_row.ends_before);
 end if;
 return base;
end $$;
commit;
