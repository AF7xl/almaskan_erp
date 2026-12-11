begin;
grant delete on public.erp_quotes to authenticated;
create policy unused_record_delete on public.erp_quotes for delete to authenticated using (status='draft' and exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_quotes.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin'));
grant delete on public.erp_invoices to authenticated;
create policy unused_record_delete on public.erp_invoices for delete to authenticated using (status='draft' and exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_invoices.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin'));
grant delete on public.erp_customer_contacts to authenticated;
create policy unused_record_delete on public.erp_customer_contacts for delete to authenticated using (exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_customer_contacts.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin'));
grant delete on public.erp_services to authenticated;
create policy unused_record_delete on public.erp_services for delete to authenticated using (exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_services.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin'));
alter table public.erp_expenses add column is_void boolean not null default false;
alter table public.erp_expenses drop constraint erp_expenses_net_fils_check;
alter table public.erp_expenses add constraint erp_expenses_net_fils_check check((is_void and net_fils=0 and vat_fils=0 and recoverable_vat_fils=0 and allocation_inputs='[]'::jsonb) or (not is_void and net_fils between 1 and 1000000000000));
grant update(is_void) on public.erp_expenses to authenticated;
drop index public.erp_expense_supplier_reference;
create unique index erp_expense_supplier_reference on public.erp_expenses(company_id,lower(trim(supplier)),lower(trim(invoice_reference))) where kind='material' and not is_void;
CREATE OR REPLACE FUNCTION erp_private.expense_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare item jsonb; pid uuid; pname text; pnumber text; amount bigint; seen uuid[]:='{}'; result jsonb:='[]';
 cumulative bigint:=0; allocated_vat bigint:=0; allocated_rec bigint:=0; part_vat bigint; part_rec bigint;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 if tg_op='UPDATE' then
  if (new.id,new.company_id,new.kind) is distinct from (old.id,old.company_id,old.kind) then raise exception 'Immutable expense identity';end if;
  if length(trim(new.correction_reason))<3 then raise exception 'Correction reason required';end if;
  new.version:=old.version+1;
 else new.created_by:=auth.uid();new.correction_reason:='';end if;
 if tg_op='UPDATE' then
  if old.is_void then raise exception 'Cancelled expenses are immutable';end if;
  if new.is_void then
   -- Cancellation retains original supplier/date/reference and all evidence.
   if (new.expense_date,new.description,new.location,new.supplier,new.invoice_reference,new.supplier_trn,new.remarks) is distinct from (old.expense_date,old.description,old.location,old.supplier,old.invoice_reference,old.supplier_trn,old.remarks) then raise exception 'Cancel without changing expense details';end if;
   new.net_fils:=0;new.vat_fils:=0;new.recoverable_vat_fils:=0;
   new.allocation_inputs:='[]';new.allocations:='[]';new.unallocated_net_fils:=0;new.unallocated_vat_fils:=0;new.unallocated_recoverable_fils:=0;
   new.updated_at:=now();return new;
  end if;
 elsif new.is_void then raise exception 'Cannot insert cancelled expense';end if;
 if new.expense_date<date '2000-01-01' or new.expense_date>(now() at time zone 'Asia/Dubai')::date then raise exception 'Invalid expense date';end if;
 if new.net_fils is null or new.net_fils<=0 or new.net_fils>1000000000000 or new.vat_fils<0 or new.vat_fils>new.net_fils or new.recoverable_vat_fils<0 or new.recoverable_vat_fils>new.vat_fils then raise exception 'Invalid expense amounts';end if;
 if jsonb_typeof(new.allocation_inputs) is distinct from 'array' or jsonb_array_length(new.allocation_inputs)>200 then raise exception 'Invalid project allocations';end if;
 if new.kind='admin' and jsonb_array_length(new.allocation_inputs)>0 then raise exception 'Administrative expenses cannot be assigned to projects';end if;
 for item in select value from jsonb_array_elements(new.allocation_inputs) loop
  pid:=(item->>'project_id')::uuid;amount:=(item->>'net_fils')::bigint;
  if pid is null or amount is null or amount<=0 or pid=any(seen) then raise exception 'Invalid or duplicate project allocation';end if;
  seen:=array_append(seen,pid);
  select p.name,p.project_number into pname,pnumber from public.erp_projects p where p.id=pid and p.company_id=new.company_id;
  if not found then raise exception 'Project not in selected company';end if;
  cumulative:=cumulative+amount;
  if cumulative>new.net_fils then raise exception 'Allocation exceeds invoice net amount';end if;
  part_vat:=round(new.vat_fils::numeric*cumulative/new.net_fils)::bigint-allocated_vat;
  part_rec:=round(new.recoverable_vat_fils::numeric*(allocated_vat+part_vat)/greatest(new.vat_fils,1))::bigint-allocated_rec;
  allocated_vat:=allocated_vat+part_vat;allocated_rec:=allocated_rec+part_rec;
  result:=result||jsonb_build_array(jsonb_build_object('project_id',pid,'project_name',pname,'project_number',pnumber,'net_fils',amount,'vat_fils',part_vat,'recoverable_vat_fils',part_rec,'gross_fils',amount+part_vat,'cost_fils',amount+part_vat-part_rec));
 end loop;
 new.allocations:=result;
 new.unallocated_net_fils:=case when new.kind='material' then new.net_fils-cumulative else 0 end;
 new.unallocated_vat_fils:=case when new.kind='material' then new.vat_fils-allocated_vat else 0 end;
 new.unallocated_recoverable_fils:=case when new.kind='material' then new.recoverable_vat_fils-allocated_rec else 0 end;
 new.updated_at:=now();return new;
end;
$function$
;
commit;