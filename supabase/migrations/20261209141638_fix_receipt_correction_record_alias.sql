begin;
create or replace function erp_private.receipt_correction_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare r public.erp_receipts%rowtype; allocation_row record; item jsonb; iid uuid; amount bigint; prior bigint; seen uuid[]:='{}'; result jsonb:='[]'; n integer;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 select * into r from public.erp_receipts x where x.id=new.receipt_id and x.company_id=new.company_id;
 if not found then raise exception 'Receipt not found';end if;
 perform 1 from public.erp_customers c where c.id=r.customer_id and c.company_id=r.company_id for update;
 if exists(select 1 from public.erp_receipt_corrections c where c.company_id=r.company_id and c.receipt_id=r.id and c.kind='void') then raise exception 'Receipt already reversed';end if;
 if exists(select 1 from public.erp_receipt_batches b where b.id=new.id) then raise exception 'Correction ID conflicts with allocation';end if;
 new.correction_date:=(now() at time zone 'Asia/Dubai')::date;
 new.created_by:=auth.uid();
 select count(*)::int+1 into n from public.erp_receipt_corrections c where c.company_id=r.company_id and c.receipt_id=r.id;
 new.correction_number:=r.receipt_number||'-C'||n;
 new.delta_fils:=0;
 if jsonb_typeof(new.inputs) is distinct from 'array' then raise exception 'Invalid correction inputs';end if;
 if new.kind='void' then
  if new.inputs<>'[]'::jsonb then raise exception 'Full receipt reversal requires no manual allocation inputs';end if;
  new.delta_fils:=-r.amount_fils;
  for allocation_row in select x.invoice_id,x.invoice_number,x.project_id,sum(x.amount_fils)::bigint amount from public.erp_allocations x where x.company_id=r.company_id and x.receipt_id=r.id group by x.invoice_id,x.invoice_number,x.project_id having sum(x.amount_fils)<>0 order by x.invoice_id loop
   if allocation_row.amount<0 then raise exception 'Negative active allocation';end if;
   result:=result||jsonb_build_array(jsonb_build_object('invoice_id',allocation_row.invoice_id,'invoice_number',allocation_row.invoice_number,'project_id',allocation_row.project_id,'amount_fils',-allocation_row.amount));
  end loop;
 elsif new.kind='unallocate' then
  if jsonb_array_length(new.inputs) not between 1 and 200 then raise exception 'Choose allocations to release';end if;
  for item in select value from jsonb_array_elements(new.inputs) loop
   iid:=(item->>'invoice_id')::uuid;amount:=(item->>'amount_fils')::bigint;
   if iid is null or amount is null or amount<=0 or iid=any(seen) then raise exception 'Invalid or duplicate release';end if;
   seen:=array_append(seen,iid);
   select coalesce(sum(x.amount_fils),0)::bigint into prior from public.erp_allocations x where x.company_id=r.company_id and x.receipt_id=r.id and x.invoice_id=iid;
   if amount>prior then raise exception 'Release exceeds current allocation';end if;
   select i.invoice_number,i.project_id into allocation_row from public.erp_invoices i where i.company_id=r.company_id and i.id=iid;
   if not found then raise exception 'Invoice not found';end if;
   result:=result||jsonb_build_array(jsonb_build_object('invoice_id',iid,'invoice_number',allocation_row.invoice_number,'project_id',allocation_row.project_id,'amount_fils',-amount));
  end loop;
 else raise exception 'Invalid correction type';end if;
 new.lines:=result;return new;
end;
$$;
commit;
