-- Review only. No hosted change or activation. Registration separately gated.
begin;
create table erp_private.launch_pilot_gate(
 singleton boolean primary key default true check(singleton),
 enabled boolean not null default false,
 launch_ends_before date not null default date '2027-01-11' check(isfinite(launch_ends_before))
);
insert into erp_private.launch_pilot_gate values(true,false,date '2027-01-11');
alter table erp_private.launch_pilot_gate enable row level security;
revoke all on erp_private.launch_pilot_gate from public,anon,authenticated,service_role;
create or replace function erp_private.review_registration(p_request uuid,p_decision text,p_reference text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid:=auth.uid(); r erp_private.registration_requests%rowtype; c integer; today date:=(statement_timestamp() at time zone 'Asia/Dubai')::date; finish date;
begin
 if not erp_private.current_saas_operator() then raise exception 'Operator required' using errcode='42501';end if;
 perform 1 from erp_private.saas_operators where user_id=actor and active for update;
 if not found or not erp_private.current_saas_operator() then raise exception 'Operator required' using errcode='42501';end if;
 perform 1 from erp_private.registration_gate where enabled for share;
 if not found then raise exception 'Registration unavailable' using errcode='42501';end if;
 p_reference:=btrim(coalesce(p_reference,''));
 if p_request is null or p_decision is null or p_decision not in ('approved','rejected') or length(p_reference) not between 1 and 150 then raise exception 'Invalid review' using errcode='22023';end if;
 -- Lock company allocation before applicant/request to match provision lock order.
 lock table public.erp_company in share row exclusive mode;
 select * into r from erp_private.registration_requests where request_id=p_request for update;
 if not found then raise exception 'Unknown request' using errcode='22023';end if;
 if r.state<>'pending' then
  if (r.state,r.reviewed_by,r.review_reference) is distinct from (p_decision,actor,p_reference) then raise exception 'Conflicting review' using errcode='23505';end if;
  return jsonb_build_object('state',r.state,'company_id',r.company_id);
 end if;
 if p_decision='approved' then
  if exists(select 1 from public.erp_company_access where user_id=r.applicant) then raise exception 'Existing access requires review' using errcode='23505';end if;
  c:=erp_private.provision_erp_tenant(r.request_id,r.applicant,r.legal_name,r.short_name,r.owner_name);
 end if;
 update erp_private.registration_requests set state=p_decision,reviewed_by=actor,reviewed_at=now(),review_reference=p_reference,company_id=c where request_id=p_request;
 -- One grant per newly approved tenant, never a payment or renewal.
 if p_decision='approved' then
   select case when today<launch_ends_before then launch_ends_before else today+14 end
   into finish from erp_private.launch_pilot_gate where enabled for share;
   if found then
     insert into erp_private.founder_access_events(request_id,company_id,actor,revision,granted,starts_on,ends_before,evidence_reference)
       values(p_request,c,actor,1,true,today,finish,p_reference);
   end if;
 end if;
 return jsonb_build_object('state',p_decision,'company_id',c);
end $$;
commit;
