begin;
create table public.erp_services(
 id uuid primary key default gen_random_uuid(),company_id integer not null references public.erp_company(id),
 name text not null check(length(trim(name)) between 1 and 250),
 description text not null check(length(trim(description)) between 1 and 1500),
 unit text not null check(unit in ('SQM','RM','NOS','L/S')),
 rate_fils bigint not null check(rate_fils between 0 and 1000000000),
 active boolean not null default true
);
create index erp_services_company_idx on public.erp_services(company_id,name,id);
alter table public.erp_services enable row level security;
revoke all on public.erp_services from public,anon,authenticated;
grant select,insert(id,company_id,name,description,unit,rate_fils,active),update(name,description,unit,rate_fils,active) on public.erp_services to authenticated;
grant select,insert,update on public.erp_services to service_role;
create policy service_read on public.erp_services for select to authenticated using(exists(select 1 from public.erp_company_access a where a.company_id=erp_services.company_id and a.user_id=(select auth.uid())));
create policy service_create on public.erp_services for insert to authenticated with check(exists(select 1 from public.erp_company_access a where a.company_id=erp_services.company_id and a.user_id=(select auth.uid())));
create policy service_update on public.erp_services for update to authenticated using(exists(select 1 from public.erp_company_access a where a.company_id=erp_services.company_id and a.user_id=(select auth.uid()))) with check(exists(select 1 from public.erp_company_access a where a.company_id=erp_services.company_id and a.user_id=(select auth.uid())));
commit;
