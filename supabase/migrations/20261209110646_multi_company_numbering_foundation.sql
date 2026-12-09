begin;
alter table public.erp_company drop constraint erp_company_id_check;
alter table public.erp_company add constraint erp_company_id_check check (id in (1,2));
alter table public.erp_company
  add column short_name text not null default 'Al Maskan' check (length(trim(short_name)) between 1 and 100),
  add column address text not null default '',
  add column trn text not null default '' check (trn = '' or trn ~ '^[0-9]{15}$'),
  add column phone text not null default '',
  add column email text not null default '',
  add column bank_name text not null default '',
  add column bank_account_name text not null default '',
  add column bank_account_number text not null default '',
  add column iban text not null default '',
  add column bank_branch text not null default '',
  add column quotation_terms text not null default '';
insert into public.erp_company(id,legal_name,short_name)
values (2,'REYAH AL MASKAN TECHNICAL SERVICES L.L.C','Reyah Al Maskan');
create table public.erp_company_access (
  user_id uuid not null references public.erp_members(user_id) on delete restrict,
  company_id integer not null references public.erp_company(id) on delete restrict,
  primary key(user_id, company_id)
);
create index erp_company_access_company_idx on public.erp_company_access(company_id);
insert into public.erp_company_access(user_id,company_id)
select m.user_id,c.id from public.erp_members m cross join public.erp_company c
where m.role='admin' and m.active;
alter table public.erp_company_access enable row level security;
revoke all on public.erp_company_access from public,anon,authenticated;
grant select on public.erp_company_access to authenticated;
grant select,insert,update,delete on public.erp_company_access to service_role;
create policy company_access_self on public.erp_company_access for select to authenticated
using (user_id=(select auth.uid()) and exists (
  select 1 from public.erp_members m where m.user_id=(select auth.uid()) and m.active and m.role='admin'
));
drop policy company_active_member_read on public.erp_company;
create policy company_admin_read on public.erp_company for select to authenticated
using (exists(select 1 from public.erp_company_access a where a.company_id=erp_company.id and a.user_id=(select auth.uid())));
create policy company_admin_update on public.erp_company for update to authenticated
using (exists(select 1 from public.erp_company_access a where a.company_id=erp_company.id and a.user_id=(select auth.uid())))
with check (exists(select 1 from public.erp_company_access a where a.company_id=erp_company.id and a.user_id=(select auth.uid())));
grant update(legal_name,short_name,address,trn,phone,email,bank_name,bank_account_name,bank_account_number,iban,bank_branch,quotation_terms) on public.erp_company to authenticated;
create table public.erp_numbering (
  company_id integer not null references public.erp_company(id) on delete restrict,
  kind text not null check (kind in ('quotation','invoice','project','receipt')),
  document_year integer not null check (document_year between 2000 and 2099),
  next_number bigint not null default 1 check(next_number between 1 and 1000000000),
  last_issued bigint not null default 0 check(last_issued >= 0),
  primary key(company_id,kind,document_year),
  check(next_number>last_issued)
);
insert into public.erp_numbering(company_id,kind,document_year)
select c.id,k.kind,extract(year from now() at time zone 'Asia/Dubai')::int
from public.erp_company c cross join (values('quotation'),('invoice'),('project'),('receipt')) k(kind);
alter table public.erp_numbering enable row level security;
revoke all on public.erp_numbering from public,anon,authenticated;
grant select on public.erp_numbering to authenticated;
grant insert(company_id,kind,document_year,next_number), update(next_number) on public.erp_numbering to authenticated;
grant select,insert,update,delete on public.erp_numbering to service_role;
create policy numbering_read on public.erp_numbering for select to authenticated
using (exists(select 1 from public.erp_company_access a where a.company_id=erp_numbering.company_id and a.user_id=(select auth.uid())));
create policy numbering_create on public.erp_numbering for insert to authenticated
with check (last_issued=0 and exists(select 1 from public.erp_company_access a where a.company_id=erp_numbering.company_id and a.user_id=(select auth.uid())));
create policy numbering_update on public.erp_numbering for update to authenticated
using (exists(select 1 from public.erp_company_access a where a.company_id=erp_numbering.company_id and a.user_id=(select auth.uid())))
with check (exists(select 1 from public.erp_company_access a where a.company_id=erp_numbering.company_id and a.user_id=(select auth.uid())));
create schema erp_private;
revoke all on schema erp_private from public,anon,authenticated;
create function erp_private.allocate_document_number(p_company integer,p_kind text,p_year integer)
returns text language plpgsql security invoker set search_path='' as $$
declare v_number bigint; v_prefix text; v_digits integer;
begin
  v_prefix := case p_kind when 'quotation' then 'QT' when 'invoice' then 'INV' when 'project' then 'PRJ' when 'receipt' then 'RV' else null end;
  if v_prefix is null then raise exception 'Invalid document kind'; end if;
  insert into public.erp_numbering(company_id,kind,document_year) values(p_company,p_kind,p_year) on conflict do nothing;
  update public.erp_numbering set last_issued=next_number,next_number=next_number+1
    where company_id=p_company and kind=p_kind and document_year=p_year
    returning last_issued into v_number;
  if v_number is null then raise exception 'Number allocation failed'; end if;
  v_digits := case when p_kind='project' then 3 else 2 end;
  return v_prefix||'-'||right(p_year::text,2)||'-'||lpad(v_number::text,greatest(v_digits,length(v_number::text)),'0');
end;
$$;
revoke all on function erp_private.allocate_document_number(integer,text,integer) from public,anon,authenticated;
commit;
