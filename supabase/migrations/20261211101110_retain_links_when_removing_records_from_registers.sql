begin;
create table public.erp_record_removals(
 company_id integer not null references public.erp_company(id),
 entity text not null check(entity in ('erp_projects','erp_customers','erp_quotes','erp_invoices')),
 record_id uuid not null,
 removed_at timestamptz not null default now(),
 removed_by uuid not null default auth.uid(),
 primary key(company_id,entity,record_id)
);
alter table public.erp_record_removals enable row level security;
revoke all on public.erp_record_removals from public,anon,authenticated;
grant select,insert(company_id,entity,record_id) on public.erp_record_removals to authenticated;
create policy removal_read on public.erp_record_removals for select to authenticated using (exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_record_removals.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin'));
create policy removal_create on public.erp_record_removals for insert to authenticated with check (exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_record_removals.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin'));
create function erp_private.validate_record_removal() returns trigger language plpgsql security invoker set search_path='' as $$
declare found_id uuid;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 if new.entity='erp_projects' then select id into found_id from public.erp_projects where company_id=new.company_id and id=new.record_id;
 elsif new.entity='erp_customers' then select id into found_id from public.erp_customers where company_id=new.company_id and id=new.record_id;
 elsif new.entity='erp_quotes' then select id into found_id from public.erp_quotes where company_id=new.company_id and id=new.record_id;
 elsif new.entity='erp_invoices' then select id into found_id from public.erp_invoices where company_id=new.company_id and id=new.record_id;
 end if;
 if found_id is null then raise exception 'Record not found in selected company';end if;
 new.removed_by:=auth.uid();new.removed_at:=now();return new;
end $$;
revoke all on function erp_private.validate_record_removal() from public,anon,authenticated;
create trigger validate_record_removal before insert on public.erp_record_removals for each row execute function erp_private.validate_record_removal();
commit;