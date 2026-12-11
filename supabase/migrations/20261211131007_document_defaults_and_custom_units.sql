begin;
alter table public.erp_company
 add column quotation_subject text not null default 'Gypsum Works' check(length(quotation_subject)<=250),
 add column quotation_notes text not null default '' check(length(quotation_notes)<=5000),
 add column invoice_subject text not null default 'Gypsum Works' check(length(invoice_subject)<=250),
 add column invoice_notes text not null default '' check(length(invoice_notes)<=5000),
 add column additional_units text not null default '' check(length(additional_units)<=1000);
grant update(quotation_subject,quotation_notes,invoice_subject,invoice_notes,additional_units) on public.erp_company to authenticated;
alter table public.erp_services drop constraint erp_services_unit_check;
alter table public.erp_services add constraint erp_services_unit_check check(unit ~ '^[A-Z0-9][A-Z0-9 ./_-]{0,19}$' and unit=trim(unit));
do $migration$
declare def text; revised text;
begin
 def:=pg_get_functiondef('erp_private.quote_guard()'::regprocedure);
 revised:=replace(def,'unit not in (''SQM'',''RM'',''NOS'',''L/S'')','(unit !~ ''^[A-Z0-9][A-Z0-9 ./_-]{0,19}$'' or unit<>trim(unit))');
 if revised=def then raise exception 'Unexpected quotation unit validator';end if;
 execute revised;
 def:=pg_get_functiondef('erp_private.invoice_guard()'::regprocedure);
 revised:=replace(def,'unit_name not in (''SQM'',''RM'',''NOS'',''L/S'')','(unit_name !~ ''^[A-Z0-9][A-Z0-9 ./_-]{0,19}$'' or unit_name<>trim(unit_name))');
 if revised=def then raise exception 'Unexpected invoice unit validator';end if;
 execute revised;
end $migration$;
commit;
