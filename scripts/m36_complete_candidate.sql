-- M36 local candidate only. Install after M34 in isolated preview/CI.
-- Do not apply to hosted projects. No provider release or real payment.
begin;
create table erp_private.saas_complete_periods (
 request_id uuid primary key references erp_private.saas_subscription_periods(request_id) on delete restrict,
 addon_fils bigint not null check(addon_fils=5000)
);
alter table erp_private.saas_complete_periods enable row level security;
revoke all on erp_private.saas_complete_periods from public,anon,authenticated,service_role;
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
     return base||jsonb_build_object('plan_code','complete','amount_fils',44900,'live_billing_eligible',true);
   end if;
   return base;
 end if;
 select * into grant_row from erp_private.founder_access_events where company_id=p_company and starts_on<=p_date order by revision desc limit 1;
 if found and grant_row.granted and (grant_row.ends_before is null or p_date<grant_row.ends_before) then
   return base||jsonb_build_object('state','complimentary','access_ends_before',grant_row.ends_before);
 end if;
 return base;
end $$;
create or replace function erp_private.founder_snapshot(p_month date)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare today date:=(statement_timestamp() at time zone 'Asia/Dubai')::date;
 month_start date:=date_trunc('month',p_month)::date;
 month_end date;
 result jsonb;
begin
 if not erp_private.current_saas_operator() then raise exception 'Operator authorization required' using errcode='42501';end if;
 if p_month is null or not isfinite(p_month) or month_start>today or month_start<date '2020-01-01' then raise exception 'Invalid month' using errcode='22023';end if;
 month_end:=(month_start+interval '1 month')::date;
 select jsonb_build_object('month',month_start,
 'income_fils',coalesce(sum(e.amount_fils) filter(where e.kind='income' and r.entry_id is null),0),
 'expense_fils',coalesce(sum(e.amount_fils) filter(where e.kind='expense' and r.entry_id is null),0))
 into result from erp_private.founder_cash_entries e left join erp_private.founder_cash_reversals r on r.entry_id=e.request_id
 where e.entry_date>=month_start and e.entry_date<month_end;
 return result||jsonb_build_object('as_of',today,
 'companies',(select coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb) from (
    select c.id,c.legal_name,erp_private.saas_entitlement(c.id,today)->>'state' state,
      erp_private.saas_entitlement(c.id,today)->>'access_ends_before' access_ends_before,
      erp_private.saas_entitlement(c.id,today)->>'plan_code' plan_code,
      erp_private.saas_entitlement(c.id,today)->'amount_fils' amount_fils,
      erp_private.saas_entitlement(c.id,today)->'live_billing_eligible' live_billing_eligible,
      coalesce(a.revision,0) access_revision,
      coalesce(a.granted and (a.ends_before is null or a.ends_before>today),false) has_grant
    from public.erp_company c join erp_private.tenant_onboarding_requests o on o.company_id=c.id
    left join lateral (select revision,granted,ends_before from erp_private.founder_access_events f where f.company_id=c.id order by revision desc limit 1) a on true
    order by c.id limit 100) x),
 'entries',(select coalesce(jsonb_agg(to_jsonb(x) order by x.entry_date desc,x.created_at desc),'[]'::jsonb) from (
   select e.request_id,e.kind,e.category,e.amount_fils,e.entry_date,e.evidence_reference,e.created_at,
     (r.entry_id is not null) reversed
   from erp_private.founder_cash_entries e left join erp_private.founder_cash_reversals r on r.entry_id=e.request_id
   where e.entry_date>=month_start and e.entry_date<month_end order by e.entry_date desc,e.created_at desc,e.request_id limit 100) x),
 'activity',(select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from (
   select company_id,case when granted then 'Free access granted' else 'Free access ended' end action,created_at
     from erp_private.founder_access_events
   union all select company_id,action,created_at from erp_private.saas_operator_commands
   union all select company_id,'Money entry recorded',created_at from erp_private.founder_cash_entries
   union all select null::integer,'Money entry reversed',created_at from erp_private.founder_cash_reversals
   order by created_at desc limit 100) x));
end $$;
create or replace function erp_private.founder_command(p_request uuid,p_action text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor_id uuid:=auth.uid(); today date:=(statement_timestamp() at time zone 'Asia/Dubai')::date;
 ref text; company integer; rev integer; duration integer; finish date; prev erp_private.founder_access_events%rowtype;
 cents bigint; day date; kind text; category text; entry uuid; original erp_private.founder_cash_entries%rowtype;
 current_state text;
begin
 if not erp_private.current_saas_operator() then raise exception 'Operator authorization required' using errcode='42501';end if;
 perform 1 from erp_private.saas_operators where user_id=actor_id and active for update;
 if not found or not erp_private.current_saas_operator() then raise exception 'Operator authorization required' using errcode='42501';end if;
 if p_request is null or jsonb_typeof(p_payload) is distinct from 'object' then raise exception 'Invalid request' using errcode='22023';end if;
 ref:=btrim(coalesce(p_payload->>'reference',''));
 if length(ref) not between 1 and 150 then raise exception 'Reference required' using errcode='22023';end if;
 if p_action in ('grant_free','end_free','record_bank_payment','record_complete_bank_payment') then
   company:=(p_payload->>'company')::integer;
   perform 1 from erp_private.tenant_onboarding_requests where company_id=company for update;
   if not found then raise exception 'Managed company required' using errcode='22023';end if;
   current_state:=erp_private.saas_entitlement(company,today)->>'state';
   if p_action in ('grant_free','end_free') then
     rev:=(p_payload->>'revision')::integer;
     select * into prev from erp_private.founder_access_events where request_id=p_request;
     if found then
       if (prev.actor,prev.company_id,prev.revision-1,prev.granted,prev.evidence_reference)
         is distinct from (actor_id,company,rev,p_action='grant_free',ref) or
         (p_action='grant_free' and (prev.ends_before-prev.starts_on) is distinct from nullif((p_payload->>'days')::integer,0)) then
         raise exception 'Conflicting request' using errcode='23505';
       end if;
       return jsonb_build_object('recorded',true);
     end if;
     select * into prev from erp_private.founder_access_events where company_id=company order by revision desc limit 1;
     if rev is distinct from coalesce(prev.revision,0) then raise exception 'Refresh required' using errcode='22023';end if;
     if p_action='grant_free' then
       duration:=(p_payload->>'days')::integer;
       if duration is null or duration not in (0,14,30,90,365) or current_state in ('active','billing_review') then raise exception 'Free access not available' using errcode='22023';end if;
       finish:=case when duration=0 then null else today+duration end;
     else
       if not coalesce(prev.granted and (prev.ends_before is null or prev.ends_before>today),false) then raise exception 'No current grant' using errcode='22023';end if;
       finish:=null;
     end if;
     insert into erp_private.founder_access_events(request_id,company_id,actor,revision,granted,starts_on,ends_before,evidence_reference)
       values(p_request,company,actor_id,rev+1,p_action='grant_free',today,finish,ref);
     return jsonb_build_object('recorded',true);
   end if;
   -- Direct bank receipts only. No Stripe or payment provider mutation.
   cents:=case when p_action='record_complete_bank_payment' then 44900 else 39900 end;
   select * into original from erp_private.founder_cash_entries where request_id=p_request;
   if found then
     if (original.actor,original.company_id,original.category,original.evidence_reference,original.amount_fils) is distinct from (actor_id,company,'bank_subscription'::text,ref,cents) then
       raise exception 'Conflicting payment request' using errcode='23505';end if;
     return jsonb_build_object('recorded',true);
   end if;
   if current_state in ('active','billing_review','scheduled') then raise exception 'Review existing subscription first' using errcode='22023';end if;
   if exists(select 1 from erp_private.saas_subscription_periods where request_id=p_request) then raise exception 'Payment request already used' using errcode='23505';end if;
   perform erp_private.record_saas_paid_month(p_request,company,ref,39900,today);
   if cents=44900 then
     insert into erp_private.saas_complete_periods(request_id,addon_fils) values(p_request,5000);
   end if;
   insert into erp_private.founder_cash_entries(request_id,actor,kind,category,amount_fils,entry_date,evidence_reference,company_id)
    values(p_request,actor_id,'income','bank_subscription',cents,today,ref,company);
   return jsonb_build_object('recorded',true);
 elsif p_action='record_cash' then
   kind:=p_payload->>'kind'; category:=p_payload->>'category'; cents:=(p_payload->>'amount_fils')::bigint; day:=(p_payload->>'date')::date;
   if category is null or category='bank_subscription' or day is null or day>today or day<date '2020-01-01' then raise exception 'Invalid entry' using errcode='22023';end if;
   select * into original from erp_private.founder_cash_entries where request_id=p_request;
   if found then
     if (original.actor,original.kind,original.category,original.amount_fils,original.entry_date,original.evidence_reference)
       is distinct from (actor_id,kind,category,cents,day,ref) then raise exception 'Conflicting entry' using errcode='23505';end if;
     return jsonb_build_object('recorded',true);
   end if;
   insert into erp_private.founder_cash_entries(request_id,actor,kind,category,amount_fils,entry_date,evidence_reference)
    values(p_request,actor_id,kind,category,cents,day,ref);
   return jsonb_build_object('recorded',true);
 elsif p_action='reverse_cash' then
   entry:=(p_payload->>'entry')::uuid;
   select * into original from erp_private.founder_cash_entries where request_id=entry for update;
   if not found or original.category='bank_subscription' then raise exception 'Payment correction requires separate reconciliation' using errcode='22023';end if;
   insert into erp_private.founder_cash_reversals(request_id,entry_id,actor,reason)
    values(p_request,entry,actor_id,ref);
   return jsonb_build_object('recorded',true);
 else raise exception 'Unknown founder action' using errcode='22023';
 end if;
end $$;
notify pgrst, 'reload schema';
commit;
