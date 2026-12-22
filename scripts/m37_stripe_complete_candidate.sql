-- Local sandbox fixture only. Install after M22 local bridge and M36.
begin;
alter table erp_private.stripe_test_bindings add column amount_fils bigint not null default 39900 check(amount_fils in (39900,44900));
create or replace function erp_private.apply_stripe_test_invoice(
 p_event text,p_invoice text,p_customer text,p_subscription text,p_price text,
 p_charge text,p_amount bigint,p_currency text,p_start date,p_end date,p_live boolean
) returns text language plpgsql security invoker set search_path=pg_catalog as $$
declare binding erp_private.stripe_test_bindings%rowtype;
 existing erp_private.stripe_test_invoices%rowtype;
 old_event text; req uuid;
begin
 if current_user<>'postgres' then raise exception 'Trusted operator required' using errcode='42501';end if;
 if p_live is distinct from false or (p_amount is null or p_amount not in (39900,44900))
 or p_currency is distinct from 'aed' or coalesce(p_event,'') !~ '^evt_[A-Za-z0-9]{1,120}$'
 or coalesce(p_invoice,'') !~ '^in_[A-Za-z0-9]{1,120}$'
 or coalesce(p_charge,'') !~ '^ch_[A-Za-z0-9]{1,120}$'
 or p_start is null or p_end is null or not isfinite(p_start) or not isfinite(p_end)
 or p_end is distinct from (p_start+interval '1 month')::date then
  raise exception 'Invalid sandbox payment or unsupported billing period' using errcode='22023';
 end if;
 select * into binding from erp_private.stripe_test_bindings where customer_id=p_customer
 and subscription_id=p_subscription and price_id=p_price for update;
 if not found or p_amount is distinct from binding.amount_fils then raise exception 'Unknown payment binding' using errcode='42501';end if;
 -- Serialize provider events even across tenants, with database uniqueness as
 -- defense in depth. No posting happens separately from event receipts.
 perform pg_advisory_xact_lock(17222,1);
 select invoice_id into old_event from erp_private.stripe_test_events where event_id=p_event;
 if found and old_event is distinct from p_invoice then
  raise exception 'Conflicting event replay' using errcode='23505';end if;
 select * into existing from erp_private.stripe_test_invoices where invoice_id=p_invoice;
 if found then
  if (existing.company_id,existing.charge_id,existing.starts_on,existing.ends_before)
     is distinct from (binding.company_id,p_charge,p_start,p_end) or
      (exists(select 1 from erp_private.saas_complete_periods where request_id=existing.request_id)) is distinct from (p_amount=44900) then
    raise exception 'Conflicting invoice replay' using errcode='23505';end if;
  insert into erp_private.stripe_test_events values(p_event,p_invoice) on conflict(event_id) do nothing;
  return 'duplicate';
 end if;
 req:=gen_random_uuid();
 if erp_private.record_saas_paid_month(req,binding.company_id,'stripe-test:'||p_invoice,39900,p_start) is distinct from p_end then
  raise exception 'Ledger period mismatch';end if;
 if p_amount=44900 then insert into erp_private.saas_complete_periods(request_id,addon_fils) values(req,5000);end if;
 insert into erp_private.stripe_test_invoices values(p_invoice,binding.company_id,p_charge,req,p_start,p_end);
 insert into erp_private.stripe_test_events values(p_event,p_invoice);
 return 'posted';
end $$;
commit;
