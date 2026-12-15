-- Operator-only, read-only aggregate diagnostics. No identifiers, document
-- contents, tokens, secrets or financial amounts are returned.
-- A zero queue does NOT prove that a scheduler or provider is operational.
begin read only;
with jobs as (
 select 'outgoing_tracking' as queue,true as enabled,next_check_at,lease_token,lease_until,failures from public.erp_einvoice_live_tracking_jobs
 union all select 'outgoing_recovery',true,next_check_at,lease_token,lease_until,failures from public.erp_einvoice_live_recovery_jobs
 union all select 'credit_checks',true,next_check_at,lease_token,lease_until,failures from public.erp_einvoice_credit_check_jobs
 union all select 'incoming_sync',enabled,next_check_at,lease_token,lease_until,failures from public.erp_incoming_sync_jobs
), kinds(queue) as (values ('outgoing_tracking'),('outgoing_recovery'),('credit_checks'),('incoming_sync'))
select k.queue,
 count(j.queue) as job_count,
 count(j.queue) filter(where j.enabled) as enabled_job_count,
 count(j.queue) filter(where j.enabled and j.next_check_at<=statement_timestamp() and (j.lease_until is null or j.lease_until<=statement_timestamp())) as due_unleased,
 count(j.queue) filter(where j.lease_token is not null and j.lease_until<=statement_timestamp()) as expired_leases,
 count(j.queue) filter(where j.failures>0) as jobs_with_failures,
 coalesce(max(j.failures),0) as max_failures
from kinds k left join jobs j on j.queue=k.queue
group by k.queue order by k.queue;
select
 (select count(*) from public.erp_einvoice_live_submissions where status in ('submitting','uncertain')) as outgoing_unconfirmed,
 (select count(*) from public.erp_einvoice_credit_issuances where status in ('submitting','uncertain')) as credit_unconfirmed,
 (select count(*) from public.erp_incoming_sync_jobs where enabled and coalesce(last_attention,0)>0) as incoming_jobs_with_attention,
 exists(select 1 from pg_extension where extname='pg_cron') as cron_installed,
 public.erp_live_submission_release_enabled() as outgoing_release,
 public.erp_live_credit_issue_enabled() as credit_release,
 public.erp_incoming_release_enabled() as incoming_release;
rollback;
