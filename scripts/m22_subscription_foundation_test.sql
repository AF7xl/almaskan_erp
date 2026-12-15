-- Run only after M21 disposable fixtures. All subscription changes rolled back.
begin;
do $test$
declare
 a integer; b integer; req uuid:=gen_random_uuid(); renewal uuid:=gen_random_uuid();
 first_ref text:='synthetic-'||gen_random_uuid()::text;
 renewal_ref text:='synthetic-'||gen_random_uuid()::text;
 role_name text;
begin
 select min(company_id),max(company_id) into a,b from erp_private.tenant_onboarding_requests;
 if a is null or a=b then raise exception 'M21 fixture missing'; end if;
 foreach role_name in array array['anon','authenticated','service_role'] loop
   if has_table_privilege(role_name,'erp_private.saas_subscription_periods','SELECT,INSERT,UPDATE,DELETE')
      or has_function_privilege(role_name,'erp_private.record_saas_paid_month(uuid,integer,text,bigint,date)','EXECUTE')
      or has_function_privilege(role_name,'erp_private.saas_subscription_state(integer,date)','EXECUTE') then
      raise exception 'Client subscription access';
   end if;
 end loop;
 if erp_private.saas_subscription_state(a,date '2027-01-30')<>'unsubscribed'
   or erp_private.saas_subscription_state(1,date '2027-01-30')<>'unmanaged' then raise exception 'Initial state'; end if;
 if erp_private.record_saas_paid_month(req,a,first_ref,39900,date '2027-01-31')<>date '2027-02-28'
  then raise exception 'Calendar boundary'; end if;
 if erp_private.record_saas_paid_month(req,a,first_ref,39900,date '2027-01-31')<>date '2027-02-28'
  then raise exception 'Replay'; end if;
 if erp_private.saas_subscription_state(a,date '2027-01-30')<>'scheduled'
  or erp_private.saas_subscription_state(a,date '2027-01-31')<>'active'
  or erp_private.saas_subscription_state(a,date '2027-02-27')<>'active'
  or erp_private.saas_subscription_state(a,date '2027-02-28')<>'expired'
  or erp_private.saas_subscription_state(b,date '2027-02-01')<>'unsubscribed' then raise exception 'Period state'; end if;
 begin
   perform erp_private.record_saas_paid_month(req,b,first_ref,39900,date '2027-01-31');
   raise exception 'Accepted changed replay';
 exception when unique_violation then null; end;
 begin
   perform erp_private.record_saas_paid_month(gen_random_uuid(),b,first_ref,39900,date '2027-01-31');
   raise exception 'Accepted reused payment';
 exception when unique_violation then null; end;
 begin
   perform erp_private.record_saas_paid_month(gen_random_uuid(),a,'synthetic-overlap',39900,date '2027-02-01');
   raise exception 'Accepted overlapping period';
 exception when invalid_parameter_value then null; end;
 begin
   perform erp_private.record_saas_paid_month(gen_random_uuid(),a,'synthetic-wrong-amount',1,date '2027-02-28');
   raise exception 'Accepted wrong amount';
 exception when invalid_parameter_value then null; end;
 begin
   perform erp_private.record_saas_paid_month(gen_random_uuid(),1,'synthetic-unmanaged',39900,date '2027-02-28');
   raise exception 'Accepted unmanaged tenant';
 exception when invalid_parameter_value then null; end;
 if erp_private.record_saas_paid_month(renewal,a,renewal_ref,39900,date '2027-02-28')<>date '2027-03-28' then raise exception 'Renewal end mismatch'; end if;
 if erp_private.saas_subscription_state(a,date '2027-02-28')<>'active'
   or erp_private.saas_subscription_state(a,date '2027-03-28')<>'expired'
   or (select count(*) from erp_private.saas_subscription_periods)<>2 then raise exception 'Renewal mismatch'; end if;
 raise notice 'M22_SUBSCRIPTION_LEDGER_REPLAY_ISOLATION_PASS';
end $test$;
rollback;
