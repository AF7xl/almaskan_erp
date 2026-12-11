begin;
create or replace function erp_private.lock_expense_projects() returns trigger language plpgsql security definer set search_path='' as $$
declare pid uuid;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then
  raise exception 'Company access denied' using errcode='42501';
 end if;
 if jsonb_typeof(new.allocation_inputs)='array' then
  for pid in select distinct (a->>'project_id')::uuid from jsonb_array_elements(new.allocation_inputs) a order by 1 loop
   perform 1 from public.erp_projects p where p.company_id=new.company_id and p.id=pid for key share;
   if not found then raise exception 'Project not in selected company'; end if;
  end loop;
 end if;
 return new;
end;
$$;
commit;