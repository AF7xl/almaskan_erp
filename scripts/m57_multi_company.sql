-- M57 staging candidate: verified owners, company-scoped entitlements, no repeated free grants.
-- Additional companies require a separate subscription. Existing first-company trial policy is unchanged.
alter table erp_private.tenant_onboarding_requests drop constraint tenant_onboarding_requests_owner_id_key;
create index if not exists m57_onboarding_owner on erp_private.tenant_onboarding_requests(owner_id);
create table erp_private.additional_company_requests (
 request_id uuid primary key references erp_private.tenant_onboarding_requests(request_id),
 owner_id uuid not null references auth.users(id),
 normalized_name text not null,
 unique(owner_id,normalized_name)
);
alter table erp_private.additional_company_requests enable row level security;
revoke all on erp_private.additional_company_requests from public,anon,authenticated;

create function erp_private.company_link_allowed(p_user uuid,p_company integer) returns boolean
language sql stable set search_path=pg_catalog as $$
 select exists(
   select 1 from public.erp_members m join public.erp_company_access a on a.user_id=m.user_id
   where m.user_id=p_user and m.active and m.role='admin' and a.company_id=p_company
   and (
     -- Preserve legacy unmanaged access only if no managed company is linked.
     (not exists(select 1 from public.erp_company_access ca join erp_private.tenant_onboarding_requests t on t.company_id=ca.company_id where ca.user_id=p_user)
      and not exists(select 1 from erp_private.tenant_onboarding_requests t where t.company_id=m.company_id))
     or (m.company_id=p_company and (
       (select count(*) from public.erp_company_access where user_id=p_user)=1
       or exists(select 1 from erp_private.registration_requests r where r.applicant=p_user and r.company_id=p_company and r.state='approved')
     ))
     or exists(select 1 from erp_private.tenant_onboarding_requests t join erp_private.additional_company_requests x on x.request_id=t.request_id
       where t.company_id=p_company and t.owner_id=p_user and x.owner_id=p_user)
   )
 );
$$;
revoke all on function erp_private.company_link_allowed(uuid,integer) from public,anon,authenticated;
create function erp_private.company_session_entitled(p_user uuid,p_company integer) returns boolean
language sql stable set search_path=pg_catalog as $$
 select erp_private.company_link_allowed(p_user,p_company) and
 case when exists(select 1 from erp_private.tenant_onboarding_requests t where t.company_id=p_company)
 then coalesce(erp_private.saas_entitlement(p_company,(statement_timestamp() at time zone 'Asia/Dubai')::date)->>'state' in ('trial','active','grace','complimentary'),false)
 else true end;
$$;
revoke all on function erp_private.company_session_entitled(uuid,integer) from public,anon,authenticated;
create or replace function erp_private.saas_session_entitled(p_user uuid) returns boolean
language sql stable set search_path=pg_catalog as $$
 select exists(select 1 from public.erp_company_access a where a.user_id=p_user and erp_private.company_session_entitled(p_user,a.company_id))
 or (p_user is not null and not exists(select 1 from public.erp_company_access a join erp_private.tenant_onboarding_requests t on t.company_id=a.company_id where a.user_id=p_user)
 and not exists(select 1 from public.erp_members m join erp_private.tenant_onboarding_requests t on t.company_id=m.company_id where m.user_id=p_user));
$$;
CREATE OR REPLACE FUNCTION erp_private.current_live_admin_session(p_company integer)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare u uuid:=auth.uid(); j jsonb:=auth.jwt(); sid text;
begin
 sid:=j->>'session_id';
 if u is null or p_company is null or p_company<=0 or j->>'role' is distinct from 'authenticated'
 or coalesce(j->>'is_anonymous','false')<>'false'
 or coalesce(sid,'') !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then return false;end if;
 if coalesce(j->>'aal','aal1')<>'aal2' and exists(
 select 1 from auth.mfa_factors f where f.user_id=u and f.status='verified'
 ) then return false;end if;
 return erp_private.company_session_entitled(u,p_company) and exists(
 select 1 from auth.sessions s join auth.users au on au.id=s.user_id
 join public.erp_members m on m.user_id=s.user_id and m.active and m.role='admin'
 join public.erp_company_access a on a.user_id=m.user_id and a.company_id=p_company
 where s.id=sid::uuid and s.user_id=u
 and not exists(select 1 from erp_private.mfa_session_cutoffs cutoff
 where cutoff.user_id=u and (s.created_at is null or s.created_at<=cutoff.revoked_before)) and (s.not_after is null or s.not_after>statement_timestamp())
 and (au.banned_until is null or au.banned_until<=statement_timestamp()) and au.deleted_at is null
 );
end $function$;
create function erp_private.my_company_catalog() returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare u uuid:=auth.uid(); rows jsonb;
begin
 if u is null or not erp_private.saas_identity_session() then return '[]'::jsonb;end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'legal_name',c.legal_name,'short_name',c.short_name,
 'can_access',erp_private.company_session_entitled(u,c.id),'subscription',erp_private.saas_entitlement(c.id,(statement_timestamp() at time zone 'Asia/Dubai')::date)) order by c.id),'[]'::jsonb)
 into rows from public.erp_company c join public.erp_company_access a on a.company_id=c.id
 where a.user_id=u and erp_private.company_link_allowed(u,c.id);
 return rows;
end $$;
create function public.erp_my_company_catalog() returns jsonb language sql stable set search_path=pg_catalog
return erp_private.my_company_catalog();
revoke all on function erp_private.my_company_catalog(),public.erp_my_company_catalog() from public,anon,authenticated;
grant execute on function erp_private.my_company_catalog(),public.erp_my_company_catalog() to authenticated;

create function erp_private.add_owned_company(p_legal text,p_short text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare u uuid:=auth.uid(); owner_name text; c integer; req uuid; normalized text; old_short text;
begin
 if u is null or not erp_private.saas_identity_session() then raise exception 'Verified session required' using errcode='42501'; end if;
 perform 1 from erp_private.registration_gate where enabled for share;
 if not found then raise exception 'Registration unavailable' using errcode='42501'; end if;
 p_legal:=btrim(coalesce(p_legal,''));p_short:=btrim(coalesce(p_short,''));
 if length(p_legal) not between 1 and 250 or length(p_short) not between 1 and 100 then raise exception 'Invalid company details' using errcode='22023';end if;
 normalized:=lower(regexp_replace(p_legal,'[[:space:]]+',' ','g'));
 lock table public.erp_company in share row exclusive mode;
 perform 1 from auth.users where id=u and email_confirmed_at is not null and deleted_at is null and not coalesce(is_anonymous,false) and (banned_until is null or banned_until<=now()) for update;
 if not found then raise exception 'Verified email required' using errcode='42501'; end if;
 select m.display_name into owner_name from public.erp_members m join erp_private.registration_requests r on r.applicant=m.user_id and r.company_id=m.company_id and r.state='approved'
 where m.user_id=u and m.active and m.role='admin' and erp_private.saas_session_entitled(u)
 and not exists(select 1 from erp_private.saas_operators o where o.user_id=u)
 and not exists(select 1 from erp_private.project_viewer_members v where v.user_id=u);
 if not found then raise exception 'An approved active owner is required' using errcode='42501';end if;
 select t.company_id,t.initial_short_name into c,old_short from erp_private.additional_company_requests ar
 join erp_private.tenant_onboarding_requests t on t.request_id=ar.request_id where ar.owner_id=u and ar.normalized_name=normalized;
 if found then
   if old_short<>p_short or not erp_private.company_link_allowed(u,c) then raise exception 'Company already registered' using errcode='23505';end if;
   return jsonb_build_object('company_id',c);
 end if;
 if exists(select 1 from erp_private.tenant_onboarding_requests t join public.erp_company ec on ec.id=t.company_id where t.owner_id=u and lower(regexp_replace(btrim(ec.legal_name),'[[:space:]]+',' ','g'))=normalized) then raise exception 'Company already registered' using errcode='23505';end if;
 if (select count(*) from erp_private.tenant_onboarding_requests t where t.owner_id=u)>=10 then raise exception 'Company limit reached' using errcode='22023';end if;
 select coalesce(max(id),0)+1 into c from public.erp_company;
 if c not between 1 and 999999999 then raise exception 'Company capacity exceeded' using errcode='22003';end if;
 req:=gen_random_uuid();
 insert into public.erp_company(id,legal_name,short_name) values(c,p_legal,p_short);
 insert into erp_private.tenant_onboarding_requests(request_id,owner_id,company_id,initial_legal_name,initial_short_name,initial_owner_name)
 values(req,u,c,p_legal,p_short,owner_name);
 insert into erp_private.additional_company_requests values(req,u,normalized);
 insert into public.erp_company_access(user_id,company_id) values(u,c);
 -- Deliberately no trial/grant/paid record. Access requires a separate paid period.
 return jsonb_build_object('company_id',c);
end $$;
create function public.erp_add_owned_company(p_legal text,p_short text) returns jsonb language sql set search_path=pg_catalog
return erp_private.add_owned_company(p_legal,p_short);
revoke all on function erp_private.add_owned_company(text,text),public.erp_add_owned_company(text,text) from public,anon,authenticated;
grant execute on function erp_private.add_owned_company(text,text),public.erp_add_owned_company(text,text) to authenticated;

-- Compatibility for old clients: the original primary company only.
CREATE OR REPLACE FUNCTION erp_private.my_saas_subscription()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare u uuid:=auth.uid(); company integer;
begin
 if u is null or not erp_private.saas_identity_session() then return null;end if;
 select m.company_id into company from public.erp_members m
 join public.erp_company_access a on a.user_id=m.user_id and a.company_id=m.company_id
 join erp_private.tenant_onboarding_requests o on o.company_id=m.company_id
 where m.user_id=u and m.active and m.role='admin';
 if not found then return null;end if;
 return erp_private.saas_entitlement(company,(statement_timestamp() at time zone 'Asia/Dubai')::date);
end $function$;
CREATE OR REPLACE FUNCTION erp_private.stage_stripe_command(p_action text, p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare a erp_private.stage_checkout%rowtype; c integer; u uuid; plan text;
 rev integer; held boolean; req uuid; start_date date; end_date date;
 previous erp_private.stage_stripe_receipts%rowtype;
 prior erp_private.stage_stripe_events%rowtype; reason text;
begin
 if p_action='prepare' then
   u:=(p_data->>'user')::uuid; plan:=p_data->>'plan';
   if plan is null or plan not in ('standard','complete') or coalesce(p_data->>'price','') !~ '^price_[A-Za-z0-9]+$' then raise exception 'Invalid plan';end if;
   select t.company_id into c from erp_private.tenant_onboarding_requests t
   
   join auth.users au on au.id=t.owner_id and au.email_confirmed_at is not null and au.deleted_at is null and coalesce(au.is_anonymous,false)=false and (au.banned_until is null or au.banned_until<=now())
   join public.erp_members m on m.user_id=t.owner_id and m.active and m.role='admin'
   join public.erp_company_access ca on ca.user_id=t.owner_id and ca.company_id=t.company_id
   where t.owner_id=u and t.company_id=coalesce((p_data->>'company')::integer,m.company_id)
   and (exists(select 1 from erp_private.registration_requests r where r.company_id=t.company_id and r.applicant=u and r.state='approved')
     or exists(select 1 from erp_private.additional_company_requests ar where ar.request_id=t.request_id and ar.owner_id=u))
   and erp_private.company_link_allowed(u,t.company_id);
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
end $function$;
CREATE OR REPLACE FUNCTION public.erp_stage_stripe_manage(p_user uuid, p_company integer)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
 select to_jsonb(a) from erp_private.stage_checkout a
 join erp_private.tenant_onboarding_requests t on t.company_id=a.company_id and t.owner_id=a.owner_id
 
 join auth.users u on u.id=a.owner_id and u.email_confirmed_at is not null and u.deleted_at is null and coalesce(u.is_anonymous,false)=false and (u.banned_until is null or u.banned_until<=now())
 join public.erp_members m on m.user_id=a.owner_id and m.active and m.role='admin'
 join public.erp_company_access ca on ca.user_id=a.owner_id and ca.company_id=a.company_id
 where (exists(select 1 from erp_private.registration_requests r where r.company_id=a.company_id and r.applicant=p_user and r.state='approved') or exists(select 1 from erp_private.additional_company_requests ar where ar.request_id=t.request_id and ar.owner_id=p_user))
 and erp_private.company_link_allowed(p_user,p_company) and a.owner_id=p_user and a.company_id=p_company and a.customer_id is not null and a.subscription_id is not null
$function$;
CREATE OR REPLACE FUNCTION erp_private.saas_operations_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare today date:=(statement_timestamp() at time zone 'Asia/Dubai')::date;
 result jsonb;
begin
 if not erp_private.current_saas_operator() then return null;end if;
 with records as (
 select c.id,c.legal_name,erp_private.saas_entitlement(c.id,today)->>'state' as state,
 erp_private.saas_entitlement(c.id,today)->>'access_ends_before' as access_ends_before,
 erp_private.saas_entitlement(c.id,today)->>'plan_code' as plan_code,
 (erp_private.saas_entitlement(c.id,today)->>'amount_fils')::bigint as amount_fils,
 (select count(*) from public.erp_members m join public.erp_company_access a on a.user_id=m.user_id where a.company_id=c.id and m.active)
 + (select count(*) from erp_private.project_viewer_members v where v.company_id=c.id and v.active) as active_members
 ,coalesce((select max(h.revision) from erp_private.saas_billing_hold_events h where h.company_id=c.id),0) as hold_revision
 from public.erp_company c join erp_private.tenant_onboarding_requests o on o.company_id=c.id
 ), summary as (
 select count(*) as total_companies,count(*) filter(where state='active') as paid_active,
 count(*) filter(where state='active' and plan_code='standard') as active_standard,
 count(*) filter(where state='active' and plan_code='complete') as active_complete,
 coalesce(sum(amount_fils) filter(where state='active'),0) as active_amount_fils,
 count(*) filter(where state='trial') as trials,count(*) filter(where state='grace') as grace,
 count(*) filter(where state='billing_review') as billing_review,
 count(*) filter(where state='expired') as expired
 from records
 ), listed as (select * from records order by id limit 100)
 select jsonb_build_object('as_of',today,'summary',to_jsonb(summary),
 'companies',(select coalesce(jsonb_agg(to_jsonb(l) order by l.id),'[]'::jsonb) from listed l),
 'list_limit',100,'currency','AED','monthly_price_fils',39900,'complete_monthly_price_fils',44900,
 'recorded_paid_periods_fils',(select coalesce(sum(p.amount_fils+coalesce(a.addon_fils,0)),0) from erp_private.saas_subscription_periods p left join erp_private.saas_complete_periods a on a.request_id=p.request_id),
 'active_plan_value_fils',summary.active_amount_fils)
 into result from summary;
 return result;
end $function$;
