-- Staging only, after M52 schema; service-role only, company and owner bound.
begin;
create or replace function public.erp_stage_stripe_manage(p_user uuid,p_company integer)
returns jsonb language sql stable security definer set search_path=pg_catalog
as $$
 select to_jsonb(a) from erp_private.stage_checkout a
 join erp_private.tenant_onboarding_requests t on t.company_id=a.company_id and t.owner_id=a.owner_id
 join erp_private.registration_requests r on r.company_id=a.company_id and r.applicant=a.owner_id and r.state='approved'
 join auth.users u on u.id=a.owner_id and u.email_confirmed_at is not null and u.deleted_at is null and coalesce(u.is_anonymous,false)=false and (u.banned_until is null or u.banned_until<=now())
 join public.erp_members m on m.user_id=a.owner_id and m.active and m.role='admin'
 join public.erp_company_access ca on ca.user_id=a.owner_id and ca.company_id=a.company_id
 where a.owner_id=p_user and a.company_id=p_company and a.customer_id is not null and a.subscription_id is not null
$$;
revoke all on function public.erp_stage_stripe_manage(uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.erp_stage_stripe_manage(uuid,integer) to service_role;
commit;
