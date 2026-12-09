begin;
create table public.erp_company (
  id integer primary key default 1 check (id = 1),
  legal_name text not null check (length(trim(legal_name)) > 0),
  currency text not null default 'AED' check (currency = 'AED'),
  timezone text not null default 'Asia/Dubai' check (timezone = 'Asia/Dubai')
);
insert into public.erp_company (id,legal_name) values (1,'AL MASKAN PLASTER & TILES CONT L.L.C.SP');
create table public.erp_members (
  user_id uuid primary key references auth.users(id) on delete restrict,
  company_id integer not null default 1 references public.erp_company(id),
  display_name text not null check (length(trim(display_name)) > 0),
  role text not null check (role in ('admin','supervisor','driver','employee')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.erp_company enable row level security;
alter table public.erp_members enable row level security;
revoke all on table public.erp_company, public.erp_members from public, anon, authenticated;
grant select on table public.erp_company, public.erp_members to authenticated;
grant select,insert,update,delete on table public.erp_company, public.erp_members to service_role;
create policy member_self_read on public.erp_members for select to authenticated
  using (user_id = (select auth.uid()) and active);
create policy company_active_member_read on public.erp_company for select to authenticated
  using (exists (select 1 from public.erp_members m where m.user_id = (select auth.uid()) and m.company_id = erp_company.id and m.active));
commit;
