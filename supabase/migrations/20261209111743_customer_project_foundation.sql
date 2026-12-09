begin;
create table public.erp_customers (
 id uuid primary key default gen_random_uuid(), company_id integer not null references public.erp_company(id),
 name text not null check(length(trim(name)) between 1 and 250), customer_type text not null default 'company' check(customer_type in ('company','individual')),
 address text not null default '', trn text not null default '' check(trn='' or trn~'^[0-9]{15}$'),
 phone text not null default '', email text not null default '', created_at timestamptz not null default now(),
 unique(company_id,id)
);
create index erp_customers_company_name_idx on public.erp_customers(company_id,name);
create table public.erp_customer_contacts (
 id uuid primary key default gen_random_uuid(), company_id integer not null, customer_id uuid not null,
 name text not null check(length(trim(name)) between 1 and 200), phone text not null default '', email text not null default '', designation text not null default '',
 foreign key(company_id,customer_id) references public.erp_customers(company_id,id) on delete restrict
);
create index erp_contacts_customer_idx on public.erp_customer_contacts(company_id,customer_id);
create table public.erp_projects (
 id uuid primary key default gen_random_uuid(), company_id integer not null, customer_id uuid not null,
 project_number text not null, name text not null check(length(trim(name)) between 1 and 250),
 lpo_number text not null default '', status text not null default 'enquiry' check(status in ('enquiry','ongoing','on_hold','completed','cancelled')),
 created_at timestamptz not null default now(),
 foreign key(company_id,customer_id) references public.erp_customers(company_id,id) on delete restrict,
 unique(company_id,project_number), unique(company_id,id)
);
create index erp_projects_customer_idx on public.erp_projects(company_id,customer_id);
create function erp_private.number_new_project() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then
  raise exception 'Company access denied' using errcode='42501';
 end if;
 new.project_number:=erp_private.allocate_document_number(new.company_id,'project',extract(year from now() at time zone 'Asia/Dubai')::integer);
 return new;
end;
$$;
revoke all on function erp_private.number_new_project() from public,anon,authenticated;
create trigger erp_projects_assign_number before insert on public.erp_projects for each row execute function erp_private.number_new_project();
alter table public.erp_customers enable row level security;
revoke all on public.erp_customers from public,anon,authenticated;
grant select,insert(id,company_id,name,customer_type,address,trn,phone,email),update(name,customer_type,address,trn,phone,email) on public.erp_customers to authenticated;
grant select,insert,update,delete on public.erp_customers to service_role;
create policy company_read on public.erp_customers for select to authenticated using (exists(select 1 from public.erp_company_access a where a.user_id=(select auth.uid()) and a.company_id=erp_customers.company_id));
create policy company_create on public.erp_customers for insert to authenticated with check (exists(select 1 from public.erp_company_access a where a.user_id=(select auth.uid()) and a.company_id=erp_customers.company_id));
create policy company_update on public.erp_customers for update to authenticated using (exists(select 1 from public.erp_company_access a where a.user_id=(select auth.uid()) and a.company_id=erp_customers.company_id)) with check (exists(select 1 from public.erp_company_access a where a.user_id=(select auth.uid()) and a.company_id=erp_customers.company_id));
alter table public.erp_customer_contacts enable row level security;
revoke all on public.erp_customer_contacts from public,anon,authenticated;
grant select,insert(id,company_id,customer_id,name,phone,email,designation),update(name,phone,email,designation) on public.erp_customer_contacts to authenticated;
grant select,insert,update,delete on public.erp_customer_contacts to service_role;
create policy company_read on public.erp_customer_contacts for select to authenticated using (exists(select 1 from public.erp_company_access a where a.user_id=(select auth.uid()) and a.company_id=erp_customer_contacts.company_id));
create policy company_create on public.erp_customer_contacts for insert to authenticated with check (exists(select 1 from public.erp_company_access a where a.user_id=(select auth.uid()) and a.company_id=erp_customer_contacts.company_id));
create policy company_update on public.erp_customer_contacts for update to authenticated using (exists(select 1 from public.erp_company_access a where a.user_id=(select auth.uid()) and a.company_id=erp_customer_contacts.company_id)) with check (exists(select 1 from public.erp_company_access a where a.user_id=(select auth.uid()) and a.company_id=erp_customer_contacts.company_id));
alter table public.erp_projects enable row level security;
revoke all on public.erp_projects from public,anon,authenticated;
grant select,insert(id,company_id,customer_id,name,lpo_number,status),update(name,lpo_number,status) on public.erp_projects to authenticated;
grant select,insert,update,delete on public.erp_projects to service_role;
create policy company_read on public.erp_projects for select to authenticated using (exists(select 1 from public.erp_company_access a where a.user_id=(select auth.uid()) and a.company_id=erp_projects.company_id));
create policy company_create on public.erp_projects for insert to authenticated with check (exists(select 1 from public.erp_company_access a where a.user_id=(select auth.uid()) and a.company_id=erp_projects.company_id));
create policy company_update on public.erp_projects for update to authenticated using (exists(select 1 from public.erp_company_access a where a.user_id=(select auth.uid()) and a.company_id=erp_projects.company_id)) with check (exists(select 1 from public.erp_company_access a where a.user_id=(select auth.uid()) and a.company_id=erp_projects.company_id));
commit;
