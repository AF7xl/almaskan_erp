-- Retire privileged actor-parameter read endpoints after v14 JWT cutover.
-- The private session-bound register definer retains its owner access.
begin;
revoke execute on function public.erp_list_live_submission_status(integer,uuid),
 public.erp_list_einvoice_credit_workspace(integer,uuid),
 public.erp_list_incoming_workspace(integer,uuid),
 public.erp_list_supplier_payables(integer,uuid)
 from public,anon,authenticated,service_role;
notify pgrst, 'reload schema';
commit;
