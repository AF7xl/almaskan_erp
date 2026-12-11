begin;
-- Only active administrators of this company may delete unused records.
grant delete on public.erp_projects,public.erp_customers to authenticated;
create policy company_delete on public.erp_projects for delete to authenticated using (
 exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_projects.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin')
);
create policy company_delete on public.erp_customers for delete to authenticated using (
 exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_customers.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin')
);
-- Lock JSON-based allocation references like foreign keys. Sorted locking
-- prevents two multi-project allocations from locking in opposite order.
create function erp_private.lock_expense_projects() returns trigger language plpgsql security definer set search_path='' as $$
declare pid uuid;
begin
 if jsonb_typeof(new.allocation_inputs)='array' then
  for pid in select distinct (a->>'project_id')::uuid from jsonb_array_elements(new.allocation_inputs) a order by 1 loop
   perform 1 from public.erp_projects p where p.company_id=new.company_id and p.id=pid for key share;
   if not found then raise exception 'Project not in selected company'; end if;
  end loop;
 end if;
 return new;
end;
$$;
revoke all on function erp_private.lock_expense_projects() from public,anon,authenticated;
create trigger erp_expense_project_reference_lock before insert or update on public.erp_expenses for each row execute function erp_private.lock_expense_projects();
-- Storage uploads must hold the project reference for their transaction too.
create function erp_private.lock_project_file_reference(p_name text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if p_name !~ '^[12]/[0-9a-f-]{36}/[0-9a-f-]{36}_[A-Za-z0-9_.-]{1,120}[.](pdf|png|jpg|jpeg)$' then return false; end if;
 perform 1 from public.erp_projects p
 join public.erp_company_access a on a.company_id=p.company_id
 join public.erp_members m on m.user_id=a.user_id
 where p.company_id::text=split_part(p_name,'/',1) and p.id::text=split_part(p_name,'/',2)
 and a.user_id=(select auth.uid()) and m.active and m.role='admin' for key share of p;
 return found;
end;
$$;
revoke all on function erp_private.lock_project_file_reference(text) from public,anon,authenticated;
grant execute on function erp_private.lock_project_file_reference(text) to authenticated;
alter policy erp_project_files_create on storage.objects with check (
 bucket_id='erp-project-files' and erp_private.lock_project_file_reference(storage.objects.name)
);
create function erp_private.guard_unused_record_delete() returns trigger language plpgsql security definer set search_path='' as $$
declare ref jsonb;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=old.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then
  raise exception 'Company access denied' using errcode='42501';
 end if;
 if tg_table_name='erp_projects' then
  ref:=jsonb_build_array(jsonb_build_object('project_id',old.id));
  if exists(select 1 from public.erp_quotes q where q.company_id=old.company_id and q.project_id=old.id)
   or exists(select 1 from public.erp_invoices i where i.company_id=old.company_id and i.project_id=old.id)
   or exists(select 1 from public.erp_expenses e where e.company_id=old.company_id and e.allocation_inputs @> ref)
   or exists(select 1 from public.erp_expense_history h where h.company_id=old.company_id and ((h.old_record->'allocation_inputs') @> ref or (h.new_record->'allocation_inputs') @> ref))
   or exists(select 1 from storage.objects o where o.bucket_id='erp-project-files' and o.name like old.company_id::text||'/'||old.id::text||'/%') then
    raise exception 'Cannot delete project: linked documents, material allocations, expense history or files exist.' using errcode='23503';
  end if;
 else
  if exists(select 1 from public.erp_projects p where p.company_id=old.company_id and p.customer_id=old.id)
   or exists(select 1 from public.erp_receipts r where r.company_id=old.company_id and r.customer_id=old.id) then
    raise exception 'Cannot delete customer: linked projects or payments exist.' using errcode='23503';
  end if;
  -- Contact persons are non-financial children of the customer. The UI
  -- explicitly confirms their removal. Other relationships remain restricted.
  delete from public.erp_customer_contacts c where c.company_id=old.company_id and c.customer_id=old.id;
 end if;
 return old;
end;
$$;
revoke all on function erp_private.guard_unused_record_delete() from public,anon,authenticated;
create trigger erp_project_delete_guard before delete on public.erp_projects for each row execute function erp_private.guard_unused_record_delete();
create trigger erp_customer_delete_guard before delete on public.erp_customers for each row execute function erp_private.guard_unused_record_delete();
commit;
