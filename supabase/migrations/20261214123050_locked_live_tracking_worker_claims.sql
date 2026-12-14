begin;
-- Worker receives only the metadata needed to perform one read-only provider GET.
-- The previous release lock and all runtime privilege restrictions remain.
create function public.erp_live_claim_next_tracking()
returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare c integer; claimed jsonb; r jsonb; j jsonb;
begin
 if not public.erp_live_submission_release_enabled() then raise exception 'Production release locked' using errcode='42501'; end if;
 select s.company_id into c from public.erp_einvoice_live_tracking_jobs q
 join public.erp_einvoice_live_submissions s on s.id=q.submission_id
 join public.erp_wafeq_live_connections l on l.company_id=s.company_id and l.status='authorized' and l.attempt_id=s.connection_attempt_id and l.grant_id=s.grant_id and l.taxpayer_id=s.taxpayer_id
 where s.status='accepted' and q.next_check_at<=clock_timestamp() and (q.lease_until is null or q.lease_until<=clock_timestamp())
 order by q.next_check_at,q.submission_id limit 1 for update of q skip locked;
 if not found then return null; end if;
 claimed:=public.erp_live_claim_tracking(c);
 if claimed is null then return null; end if;
 r:=claimed->'record'; j:=claimed->'lease';
 return jsonb_build_object('company_id',r->'company_id','submission_id',r->'id','document_id',r->'document_id','taxpayer_id',r->'taxpayer_id','grant_id',r->'grant_id','lease_token',j->'lease_token','lease_until',j->'lease_until');
end $$;
revoke all on function public.erp_live_claim_next_tracking() from public,anon,authenticated,service_role;
create function public.erp_live_tracking_lease_active(p_company integer,p_submission uuid,p_lease uuid)
returns boolean language sql security invoker set search_path=pg_catalog as $$
 select public.erp_live_submission_release_enabled() and exists(
 select 1 from public.erp_einvoice_live_tracking_jobs q
 join public.erp_einvoice_live_submissions s on s.id=q.submission_id
 join public.erp_wafeq_live_connections l on l.company_id=s.company_id and l.status='authorized' and l.attempt_id=s.connection_attempt_id and l.grant_id=s.grant_id and l.taxpayer_id=s.taxpayer_id
 where s.company_id=p_company and s.id=p_submission and s.status='accepted' and q.lease_token=p_lease and q.lease_until>clock_timestamp())
$$;
revoke all on function public.erp_live_tracking_lease_active(integer,uuid,uuid) from public,anon,authenticated,service_role;
commit;