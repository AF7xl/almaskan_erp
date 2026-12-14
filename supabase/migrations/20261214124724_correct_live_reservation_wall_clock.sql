begin;
-- Reservation follows confirmation even when both run in one transaction.
alter table public.erp_einvoice_live_submissions alter column reserved_at set default clock_timestamp();
alter table public.erp_einvoice_live_submissions alter column updated_at set default clock_timestamp();
commit;