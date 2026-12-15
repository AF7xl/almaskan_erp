-- M22 operator payment exception control; local integration run 49588459087 passed.
-- A billing hold is not a refund, cancellation of a provider subscription, or
-- deletion of customer records. No provider calls or financial side effects.
begin;
create table erp_private.saas_billing_hold_events (
 request_id uuid primary key,
 company_id integer not null references erp_private.tenant_onboarding_requests(company_id) on delete restrict,
 revision integer not null check(revision>0),
 held boolean not null,
 reason text not null check(reason in ('refund_review','dispute_review','payment_mismatch','customer_request','review_resolved')),
 evidence_reference text not null check(length(evidence_reference) between 1 and 150),
 recorded_at timestamptz not null default now(),
 unique(company_id,revision),
 check(held=(reason<>'review_resolved'))
);
alter table erp_private.saas_billing_hold_events enable row level security;
revoke all on erp_private.saas_billing_hold_events from public,anon,authenticated,service_role;

create function erp_private.set_saas_billing_hold(
 p_request uuid,p_company integer,p_expected_revision integer,p_held boolean,p_reason text,p_reference text
) returns integer language plpgsql security invoker set search_path=pg_catalog as $$
declare previous erp_private.saas_billing_hold_events%rowtype;
 latest erp_private.saas_billing_hold_events%rowtype; next_revision integer;
begin
 if current_user<>'postgres' then raise exception 'Operator required' using errcode='42501';end if;
 p_reference:=btrim(coalesce(p_reference,''));
 if p_request is null or p_company is null or p_expected_revision is null or p_expected_revision<0
 or p_held is null or p_reason is null or p_reason not in ('refund_review','dispute_review','payment_mismatch','customer_request','review_resolved')
 or p_held is distinct from (p_reason<>'review_resolved') or length(p_reference) not between 1 and 150 then
  raise exception 'Invalid billing review command' using errcode='22023';
 end if;
 perform 1 from erp_private.tenant_onboarding_requests where company_id=p_company for update;
 if not found then raise exception 'Managed tenant required' using errcode='22023';end if;
 select * into previous from erp_private.saas_billing_hold_events where request_id=p_request;
 if found then
  if (previous.company_id,previous.revision-1,previous.held,previous.reason,previous.evidence_reference)
   is distinct from (p_company,p_expected_revision,p_held,p_reason,p_reference) then
    raise exception 'Conflicting billing command' using errcode='23505';
  end if;
  return previous.revision;
 end if;
 select * into latest from erp_private.saas_billing_hold_events where company_id=p_company order by revision desc limit 1;
 if coalesce(latest.revision,0)<>p_expected_revision or coalesce(latest.held,false)=p_held then
  raise exception 'Stale or redundant billing command' using errcode='22023';
 end if;
 next_revision:=p_expected_revision+1;
 insert into erp_private.saas_billing_hold_events(request_id,company_id,revision,held,reason,evidence_reference)
 values(p_request,p_company,next_revision,p_held,p_reason,p_reference);
 return next_revision;
end $$;
revoke all on function erp_private.set_saas_billing_hold(uuid,integer,integer,boolean,text,text)
 from public,anon,authenticated,service_role;
-- Preserve original entitlement calculation and add a fail-closed hold.
alter function erp_private.saas_entitlement(integer,date) rename to saas_entitlement_without_hold;
create function erp_private.saas_entitlement(p_company integer,p_date date)
returns jsonb language plpgsql stable security invoker set search_path=pg_catalog as $$
declare base jsonb;
begin
 base:=erp_private.saas_entitlement_without_hold(p_company,p_date);
 if base is null then return null;end if;
 if coalesce((select held from erp_private.saas_billing_hold_events where company_id=p_company order by revision desc limit 1),false) then
  return base||jsonb_build_object('state','billing_review','access_ends_before',null);
 end if;
 return base;
end $$;
revoke all on function erp_private.saas_entitlement(integer,date) from public,anon,authenticated,service_role;
-- PL/pgSQL call sites are parsed on execution; explicit recompile verifies
-- that both status and session entitlement resolve the new named wrapper.
do $rebind$
declare d text;
begin
 d:=pg_get_functiondef('erp_private.saas_session_entitled(uuid)'::regprocedure);
 if position('erp_private.saas_entitlement(' in d)=0 then raise exception 'Unexpected entitlement baseline';end if;
 execute d;
 d:=pg_get_functiondef('erp_private.my_saas_subscription()'::regprocedure);
 if position('erp_private.saas_entitlement(' in d)=0 then raise exception 'Unexpected status baseline';end if;
 execute d;
end $rebind$;
commit;
