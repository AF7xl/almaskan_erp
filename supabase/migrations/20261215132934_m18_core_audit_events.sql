-- M18.6 candidate: minimized append-only metadata audit.
-- No record content, financial values, tokens, addresses or bank details.
begin;
create table public.erp_audit_events(
 id uuid primary key default gen_random_uuid(),
 company_id integer not null references public.erp_company(id) on delete restrict,
 occurred_at timestamptz not null default clock_timestamp(),
 actor_id uuid,
 actor_kind text not null check(actor_kind in ('authenticated','system')),
 entity text not null,
 record_key text not null check(length(record_key) between 1 and 160),
 operation text not null check(operation in ('INSERT','UPDATE','DELETE')),
 transaction_id bigint not null default txid_current()
);
alter table public.erp_audit_events enable row level security;
revoke all on public.erp_audit_events from public,anon,authenticated,service_role;
grant select on public.erp_audit_events to authenticated;
create index erp_audit_company_time on public.erp_audit_events(company_id,occurred_at desc,id);
create policy erp_audit_company_read on public.erp_audit_events for select to authenticated
 using (public.erp_current_live_admin_session(company_id));
create function erp_private.capture_erp_audit() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
declare row_data jsonb; cid integer; rid text; actor uuid;
begin
 if tg_op='UPDATE' and to_jsonb(old)=to_jsonb(new) then return new;end if;
 if tg_op='DELETE' then row_data:=to_jsonb(old);else row_data:=to_jsonb(new);end if;
 cid:=case when tg_table_name='erp_company' then (row_data->>'id')::integer else (row_data->>'company_id')::integer end;
 rid:=case when tg_table_name='erp_document_designs' then row_data->>'kind'
 when tg_table_name='erp_record_removals' then (row_data->>'entity')||':'||(row_data->>'record_id')
 else coalesce(row_data->>'id',row_data->>'user_id',row_data->>'quote_id') end;
 if cid is null or rid is null then raise exception 'Missing audit identity for %',tg_table_name;end if;
 actor:=case when auth.jwt()->>'role'='authenticated' then auth.uid() else null end;
 insert into public.erp_audit_events(company_id,actor_id,actor_kind,entity,record_key,operation)
 values(cid,actor,case when actor is null then 'system' else 'authenticated' end,tg_table_name,rid,tg_op);
 if tg_op='DELETE' then return old;end if;return new;
end $$;
revoke all on function erp_private.capture_erp_audit() from public,anon,authenticated,service_role;
do $audit$
declare t text;
begin
 foreach t in array array['erp_company','erp_company_access','erp_members','erp_customers','erp_projects','erp_quotes','erp_invoices','erp_receipts','erp_receipt_batches','erp_receipt_corrections','erp_invoice_credits','erp_expenses','erp_project_estimates','erp_project_lpos','erp_lpo_expense_matches','erp_cost_templates','erp_document_designs','erp_document_wording_options','erp_record_removals','erp_quote_cancellations','erp_quote_unapprovals','erp_variation_lpos']
 loop
 execute format('create trigger m18_capture_audit after insert or update or delete on public.%I for each row execute function erp_private.capture_erp_audit()',t);
 end loop;
end $audit$;
commit;
