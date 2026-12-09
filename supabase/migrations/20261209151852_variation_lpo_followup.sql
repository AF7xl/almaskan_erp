begin;
create table public.erp_variation_lpos (
 quote_id uuid primary key,
 company_id integer not null,
 lpo_number text not null default '' check(length(trim(lpo_number))<=200),
 foreign key(company_id,quote_id) references public.erp_quotes(company_id,id)
);
create index erp_variation_lpos_company_idx on public.erp_variation_lpos(company_id,quote_id);
alter table public.erp_variation_lpos enable row level security;
revoke all on public.erp_variation_lpos from public,anon,authenticated;
grant select,insert(quote_id,company_id,lpo_number),update(lpo_number) on public.erp_variation_lpos to authenticated;
grant select,insert,update on public.erp_variation_lpos to service_role;
create policy variation_lpo_read on public.erp_variation_lpos for select to authenticated using(exists(select 1 from public.erp_company_access a where a.company_id=erp_variation_lpos.company_id and a.user_id=(select auth.uid())));
create policy variation_lpo_create on public.erp_variation_lpos for insert to authenticated with check(exists(select 1 from public.erp_company_access a where a.company_id=erp_variation_lpos.company_id and a.user_id=(select auth.uid())) and exists(select 1 from public.erp_quotes q where q.id=erp_variation_lpos.quote_id and q.company_id=erp_variation_lpos.company_id and q.kind='variation' and q.status in ('issued','approved')));
create policy variation_lpo_update on public.erp_variation_lpos for update to authenticated using(exists(select 1 from public.erp_company_access a where a.company_id=erp_variation_lpos.company_id and a.user_id=(select auth.uid())) and exists(select 1 from public.erp_quotes q where q.id=erp_variation_lpos.quote_id and q.company_id=erp_variation_lpos.company_id and q.kind='variation' and q.status in ('issued','approved'))) with check(exists(select 1 from public.erp_company_access a where a.company_id=erp_variation_lpos.company_id and a.user_id=(select auth.uid())) and exists(select 1 from public.erp_quotes q where q.id=erp_variation_lpos.quote_id and q.company_id=erp_variation_lpos.company_id and q.kind='variation' and q.status in ('issued','approved')));
create view public.erp_variations_without_lpo with(security_invoker=true) as
with latest as (
 select distinct on(q.company_id,q.family_id) q.id,q.company_id,q.project_id,q.quote_number,q.subject,q.total_fils,q.issued_at
 from public.erp_quotes q where q.kind='variation' and q.status in ('issued','approved')
 order by q.company_id,q.family_id,q.revision desc
)
select q.*,p.name as project_name from latest q join public.erp_projects p on p.id=q.project_id and p.company_id=q.company_id
left join public.erp_variation_lpos l on l.quote_id=q.id and l.company_id=q.company_id
where coalesce(trim(l.lpo_number),'')='';
revoke all on public.erp_variations_without_lpo from public,anon,authenticated;
grant select on public.erp_variations_without_lpo to authenticated,service_role;
commit;
