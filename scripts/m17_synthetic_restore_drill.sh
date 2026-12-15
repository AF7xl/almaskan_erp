#!/usr/bin/env bash
# Disposable GitHub Actions Supabase stack only. This is a selected-data logical
# export/restore rehearsal, NOT a full Supabase or storage backup.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "${CI:-}" == true ]] || { echo "REFUSED: CI only"; exit 1; }
umask 077
container=supabase_db_almaskan_erp_local
scratch="m17_restore_${GITHUB_RUN_ID:?}_$$"
[[ "$scratch" =~ ^m17_restore_[0-9]+_[0-9]+$ ]] || exit 1
work=$(mktemp -d)
created=false
cleanup() {
  if [[ "$created" == true ]]; then
    docker exec "$container" dropdb -U postgres --if-exists "$scratch" >/dev/null
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT
start=$(date +%s)
# Source is the local container's synthetic fixture DB. No connection URLs
# and no customer, hosted or secret data. Only this selected financial archive.
docker exec -i "$container" psql -X -q -U postgres -d postgres -v ON_ERROR_STOP=1 > "$work/backup.copy" <<'SQL'
COPY (
 select entity,record from (
   select 'invoices' as entity,to_jsonb(i) as record from public.erp_invoices i
   union all select 'quotes',to_jsonb(q) from public.erp_quotes q
   union all select 'expenses',to_jsonb(e) from public.erp_expenses e
   union all select 'einvoice_drafts',to_jsonb(d) from public.erp_einvoice_local_drafts d
   union all select 'receipts',to_jsonb(r) from public.erp_receipts r
   union all select 'credits',to_jsonb(c) from public.erp_invoice_credits c
   union all select 'receipt_corrections',to_jsonb(r) from public.erp_receipt_corrections r
   union all select 'company_designs',to_jsonb(d) from public.erp_document_designs d
   union all select 'design_snapshots',to_jsonb(d) from public.erp_document_design_snapshots d
   union all select 'estimates',to_jsonb(e) from public.erp_project_estimates e
   union all select 'supplier_orders',to_jsonb(l) from public.erp_project_lpos l
   union all select 'order_matches',to_jsonb(m) from public.erp_lpo_expense_matches m
   union all select 'audit_events',to_jsonb(a) from public.erp_audit_events a
 ) x order by entity,record::text
) TO STDOUT;
SQL
test -s "$work/backup.copy"
docker exec "$container" createdb -U postgres -T template0 "$scratch"
created=true
docker exec "$container" psql -X -q -U postgres -d "$scratch" -v ON_ERROR_STOP=1 -c 'create table restored_fiscal_archive(entity text not null, record jsonb not null);'
docker exec -i "$container" psql -X -q -U postgres -d "$scratch" -v ON_ERROR_STOP=1 -c 'COPY restored_fiscal_archive FROM STDIN;' < "$work/backup.copy"
docker exec "$container" psql -X -q -U postgres -d "$scratch" -v ON_ERROR_STOP=1 -c "COPY (select entity,record from restored_fiscal_archive order by entity,record::text) TO STDOUT;" > "$work/restored.copy"
# Whole-row equality includes monetary amounts and archived evidence. Verify
# minimum fixture coverage; no customer data or archive bytes are logged.
cmp -s "$work/backup.copy" "$work/restored.copy"
docker exec -i "$container" psql -X -q -U postgres -d "$scratch" -v ON_ERROR_STOP=1 <<'SQL'
do $$
begin
 if not exists(select 1 from restored_fiscal_archive where entity='invoices')
 or not exists(select 1 from restored_fiscal_archive where entity='quotes')
 or not exists(select 1 from restored_fiscal_archive where entity='einvoice_drafts')
 then raise exception 'Missing required synthetic records'; end if;
 if not exists(select 1 from restored_fiscal_archive where entity='receipts')
 or not exists(select 1 from restored_fiscal_archive where entity='audit_events')
 or not exists(select 1 from restored_fiscal_archive where entity='supplier_orders')
 or not exists(select 1 from restored_fiscal_archive where entity='order_matches')
 then raise exception 'Missing required expanded synthetic records';end if;
 if exists(select 1 from restored_fiscal_archive where entity='invoices'
 and (record->>'net_fils')::bigint+(record->>'vat_fils')::bigint is distinct from (record->>'total_fils')::bigint)
 then raise exception 'Restored invoice total mismatch';end if;
end $$;
SQL
echo "M17_SYNTHETIC_SELECTED_DATA_RESTORE_PASS elapsed_seconds=$(($(date +%s)-start))"
