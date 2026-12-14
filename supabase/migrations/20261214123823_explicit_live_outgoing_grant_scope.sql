begin;
alter table public.erp_wafeq_live_connections add column requested_mode text not null default 'read_only' check(requested_mode in ('read_only','outgoing'));
alter table public.erp_wafeq_live_connections add column approved_scopes text[] not null default '{}';
-- Earlier read-only callbacks verified these two exact scopes.
update public.erp_wafeq_live_connections set approved_scopes=array['invoices:read','taxpayer:read'] where status='authorized';
alter table public.erp_wafeq_live_connections add constraint erp_live_exact_granted_scopes check(
 (status<>'authorized' and approved_scopes='{}'::text[]) or
 (status='authorized' and ((requested_mode='read_only' and approved_scopes=array['invoices:read','taxpayer:read']) or (requested_mode='outgoing' and approved_scopes=array['invoices:read','invoices:write','taxpayer:read'])))
);
-- Read-only grants cannot reserve or claim a production transmission, even
-- if the existing release gate is later changed.
create function public.erp_live_require_outgoing_grant()
returns trigger language plpgsql security invoker set search_path=pg_catalog as $$
begin
 if tg_op='INSERT' or (tg_op='UPDATE' and old.status='reserved' and new.status='submitting') then
   if not exists(select 1 from public.erp_wafeq_live_connections c where c.company_id=new.company_id and c.status='authorized' and c.requested_mode='outgoing' and c.approved_scopes=array['invoices:read','invoices:write','taxpayer:read'] and c.attempt_id=new.connection_attempt_id and c.taxpayer_id=new.taxpayer_id and c.grant_id=new.grant_id) then
      raise exception 'Explicit outgoing grant required' using errcode='42501';
   end if;
 end if;
 return new;
end $$;
revoke all on function public.erp_live_require_outgoing_grant() from public,anon,authenticated,service_role;
create trigger erp_live_require_outgoing_grant before insert or update on public.erp_einvoice_live_submissions for each row execute function public.erp_live_require_outgoing_grant();
commit;