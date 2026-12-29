-- Local M38 candidate only. Requires M36. Never apply to hosted projects.
begin;
create or replace function erp_private.saas_operations_overview()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare today date:=(statement_timestamp() at time zone 'Asia/Dubai')::date;
 result jsonb;
begin
 if not erp_private.current_saas_operator() then return null;end if;
 with records as (
 select c.id,c.legal_name,erp_private.saas_entitlement(c.id,today)->>'state' as state,
 erp_private.saas_entitlement(c.id,today)->>'access_ends_before' as access_ends_before,
 erp_private.saas_entitlement(c.id,today)->>'plan_code' as plan_code,
 (erp_private.saas_entitlement(c.id,today)->>'amount_fils')::bigint as amount_fils,
 (select count(*) from public.erp_members m where m.company_id=c.id and m.active)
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
end $$;
notify pgrst, 'reload schema';
commit;
