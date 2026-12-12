begin;
create table public.erp_einvoice_company_profiles (company_id integer primary key references public.erp_company(id) on delete restrict, tin text not null default '' check(tin='' or tin ~ '^1[0-9]{9}$'),
 street text not null default '' check(length(street)<=250 and street=btrim(street)),
 city text not null default '' check(length(city)<=100 and city=btrim(city)),
 emirate text not null default '' check(emirate in ('','AUH','DXB','SHJ','AJM','UAQ','RAK','FUJ')),
 licence_number text not null default '' check(length(licence_number)<=100 and licence_number=btrim(licence_number)),
 licence_authority text not null default '' check(length(licence_authority)<=200 and licence_authority=btrim(licence_authority)),
 revision integer not null default 1 check(revision>0),
 check((licence_number='')=(licence_authority='')));
alter table public.erp_einvoice_company_profiles enable row level security;
revoke all on public.erp_einvoice_company_profiles from public,anon,authenticated;
grant select,insert on public.erp_einvoice_company_profiles to authenticated;
grant update(tin,street,city,emirate,licence_number,licence_authority,revision) on public.erp_einvoice_company_profiles to authenticated;
grant all on public.erp_einvoice_company_profiles to service_role;
create policy einvoice_profile_read on public.erp_einvoice_company_profiles for select to authenticated using (exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_einvoice_company_profiles.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin'));
create policy einvoice_profile_insert on public.erp_einvoice_company_profiles for insert to authenticated with check (exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_einvoice_company_profiles.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin'));
create policy einvoice_profile_update on public.erp_einvoice_company_profiles for update to authenticated using (exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_einvoice_company_profiles.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin')) with check (exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_einvoice_company_profiles.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin'));
create table public.erp_einvoice_customer_profiles (company_id integer not null, customer_id uuid not null, primary key(company_id,customer_id), foreign key(company_id,customer_id) references public.erp_customers(company_id,id) on delete cascade, tin text not null default '' check(tin='' or tin ~ '^1[0-9]{9}$'),
 street text not null default '' check(length(street)<=250 and street=btrim(street)),
 city text not null default '' check(length(city)<=100 and city=btrim(city)),
 emirate text not null default '' check(emirate in ('','AUH','DXB','SHJ','AJM','UAQ','RAK','FUJ')),
 licence_number text not null default '' check(length(licence_number)<=100 and licence_number=btrim(licence_number)),
 licence_authority text not null default '' check(length(licence_authority)<=200 and licence_authority=btrim(licence_authority)),
 revision integer not null default 1 check(revision>0),
 check((licence_number='')=(licence_authority='')));
alter table public.erp_einvoice_customer_profiles enable row level security;
revoke all on public.erp_einvoice_customer_profiles from public,anon,authenticated;
grant select,insert on public.erp_einvoice_customer_profiles to authenticated;
grant update(tin,street,city,emirate,licence_number,licence_authority,revision) on public.erp_einvoice_customer_profiles to authenticated;
grant all on public.erp_einvoice_customer_profiles to service_role;
create policy einvoice_profile_read on public.erp_einvoice_customer_profiles for select to authenticated using (exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_einvoice_customer_profiles.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin'));
create policy einvoice_profile_insert on public.erp_einvoice_customer_profiles for insert to authenticated with check (exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_einvoice_customer_profiles.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin'));
create policy einvoice_profile_update on public.erp_einvoice_customer_profiles for update to authenticated using (exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_einvoice_customer_profiles.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin')) with check (exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=erp_einvoice_customer_profiles.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin'));
commit;