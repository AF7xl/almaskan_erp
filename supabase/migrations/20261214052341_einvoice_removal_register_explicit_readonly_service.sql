begin;
revoke all on public.erp_record_removals from service_role;
grant select on public.erp_record_removals to service_role;
commit;
