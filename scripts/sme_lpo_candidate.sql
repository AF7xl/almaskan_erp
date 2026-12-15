-- M20 simple LPO register candidate. Apply in disposable CI after estimation.
-- Records orders, never invoices or expenses. Does not alter existing billing caps.
begin;
create table public.erp_project_lpos (
 id uuid primary key,
 company_id integer not null references public.erp_company(id),
 project_id uuid not null references public.erp_projects(id) on delete restrict,
 direction text not null check(direction in ('received','issued')),
 previous_id uuid unique references public.erp_project_lpos(id) on delete restrict,
 revision integer not null check(revision>=1),
 quote_id uuid references public.erp_quotes(id) on delete restrict,
 reference text not null check(length(reference) between 1 and 120),
 order_date date not null,
 counterparty text not null check(length(counterparty) between 1 and 300),
 description text not null check(length(description) between 1 and 1500),
 net_fils bigint not null check(net_fils between 1 and 1000000000000),
 vat_fils bigint not null check(vat_fils between 0 and 1000000000000),
 status text not null check(status in ('recorded','cancelled')),
 created_by uuid not null,
 created_at timestamptz not null default now()
);
create table public.erp_lpo_counters (
 company_id integer not null references public.erp_company(id),
 order_year integer not null,
 last_number bigint not null check(last_number>0),
 primary key(company_id,order_year)
);
alter table public.erp_lpo_counters enable row level security;
revoke all on public.erp_lpo_counters from public,anon,authenticated,service_role;
create index erp_project_lpos_scope on public.erp_project_lpos(company_id,project_id,created_at desc);
alter table public.erp_project_lpos enable row level security;
revoke all on public.erp_project_lpos from public,anon,authenticated,service_role;
grant select on public.erp_project_lpos to authenticated;
create policy lpo_register_read on public.erp_project_lpos for select to authenticated using(public.erp_current_live_admin_session(company_id));
-- Immutable historical records. A revision/cancellation supersedes one prior
-- record and is not a second purchase/revenue event.
create function erp_private.save_simple_lpo(p_company integer,p_project uuid,p_id uuid,p_previous uuid,p_direction text,p_quote uuid,p_reference text,p_date date,p_counterparty text,p_description text,p_net bigint,p_vat bigint,p_cancel boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $m20$
declare old public.erp_project_lpos%rowtype; q public.erp_quotes%rowtype; result public.erp_project_lpos%rowtype; rev integer:=1; ref text; party text; descr text; next_status text; cust uuid; order_year integer; next_number bigint;
begin
 perform erp_private.sme_project_check(p_company,p_project);
 -- Serialize LPO references across every project in the selected company.
 perform pg_advisory_xact_lock(17220,p_company);
 if p_id is null or p_direction is null or p_direction not in ('received','issued') or p_cancel is null or p_date is null or p_date>'2099-12-31'::date or p_date<'2000-01-01'::date
 or p_net is null or p_net not between 1 and 1000000000000 or p_vat is null or p_vat not between 0 and 1000000000000
 or coalesce(length(btrim(p_description)),0) not between 1 and 1500 then raise exception 'Invalid LPO' using errcode='22023';end if;
 ref:=btrim(coalesce(p_reference,''));descr:=btrim(p_description);
 next_status:=case when p_cancel then 'cancelled' else 'recorded' end;
 if p_direction='received' then
   select p.customer_id,c.name into cust,party from public.erp_projects p join public.erp_customers c on c.id=p.customer_id and c.company_id=p.company_id where p.id=p_project and p.company_id=p_company;
   if party is null or p_quote is null or length(ref) not between 1 and 120 then raise exception 'Customer reference and quotation required' using errcode='22023';end if;
   select * into q from public.erp_quotes where id=p_quote and company_id=p_company and project_id=p_project;
   if not found then raise exception 'Quotation unavailable' using errcode='42501';end if;
   -- Cancellation may be recorded even after the quotation was cancelled.
   if not p_cancel and (q.status<>'approved' or exists(select 1 from public.erp_quotes newer where newer.family_id=q.family_id and newer.revision>q.revision and newer.status='approved') or p_net>q.net_fils) then raise exception 'Select current approved quotation and supported amount' using errcode='22023';end if;
 else
   if p_quote is not null then raise exception 'Supplier orders do not link a sales quotation' using errcode='22023';end if;
   party:=btrim(coalesce(p_counterparty,''));
   if length(party) not between 1 and 300 or length(ref)>120 then raise exception 'Supplier name required' using errcode='22023';end if;
   if ref='' then
     select reference into ref from public.erp_project_lpos where id=p_id and company_id=p_company and project_id=p_project and direction='issued';
     if not found then
       if p_previous is not null then raise exception 'Revision must retain supplier order reference' using errcode='22023';end if;
       order_year:=extract(year from p_date)::integer;
       insert into public.erp_lpo_counters(company_id,order_year,last_number) values(p_company,order_year,1)
       on conflict(company_id,order_year) do update set last_number=public.erp_lpo_counters.last_number+1 returning last_number into next_number;
       ref:='LPO-'||order_year::text||'-'||lpad(next_number::text,greatest(4,length(next_number::text)),'0');
     end if;
   elsif p_previous is null and not exists(select 1 from public.erp_project_lpos where id=p_id and company_id=p_company and project_id=p_project and direction='issued') then
     raise exception 'New supplier order number is generated automatically' using errcode='22023';
   end if;
 end if;
 select * into old from public.erp_project_lpos where id=p_id;
 if found then
   if (old.company_id,old.project_id,old.previous_id,old.direction,old.quote_id,old.reference,old.order_date,old.counterparty,old.description,old.net_fils,old.vat_fils,old.status,old.created_by) is distinct from (p_company,p_project,p_previous,p_direction,p_quote,ref,p_date,party,descr,p_net,p_vat,next_status,auth.uid()) then raise exception 'LPO request reused with different data' using errcode='22023';end if;
   return to_jsonb(old);
 end if;
 if p_previous is not null then
   select * into old from public.erp_project_lpos where id=p_previous and company_id=p_company and project_id=p_project and direction=p_direction;
   if not found or old.status='cancelled' or old.quote_id is distinct from p_quote or exists(select 1 from public.erp_project_lpos where previous_id=p_previous) then raise exception 'Revise latest active order only' using errcode='22023';end if;
   rev:=old.revision+1;
   if p_direction='issued' and old.reference<>ref then raise exception 'Supplier order number cannot change' using errcode='22023';end if;
   if p_cancel and (old.reference,old.order_date,old.counterparty,old.description,old.net_fils,old.vat_fils) is distinct from (ref,p_date,party,descr,p_net,p_vat) then raise exception 'Cancellation must preserve order details' using errcode='22023';end if;
 elsif p_cancel then raise exception 'Select an existing order to cancel' using errcode='22023';end if;
 -- Active duplicate references: company+supplier/customer scope. Historical
 -- versions remain immutable. Reusing a cancelled reference requires review.
 if not p_cancel and exists(
   select 1 from public.erp_project_lpos l join public.erp_projects p on p.id=l.project_id
   where l.company_id=p_company and l.direction=p_direction and lower(l.reference)=lower(ref)
     and (p_previous is null or l.id<>p_previous)
     and not exists(select 1 from public.erp_project_lpos newer where newer.previous_id=l.id)
     and (p_direction='issued' or p.customer_id=cust)
 ) then raise exception 'LPO reference already exists' using errcode='22023';end if;
 insert into public.erp_project_lpos(id,company_id,project_id,direction,previous_id,revision,quote_id,reference,order_date,counterparty,description,net_fils,vat_fils,status,created_by)
 values(p_id,p_company,p_project,p_direction,p_previous,rev,p_quote,ref,p_date,party,descr,p_net,p_vat,next_status,auth.uid()) returning * into result;
 return to_jsonb(result);
end $m20$;
create function public.erp_save_simple_lpo(p_company integer,p_project uuid,p_id uuid,p_previous uuid,p_direction text,p_quote uuid,p_reference text,p_date date,p_counterparty text,p_description text,p_net bigint,p_vat bigint,p_cancel boolean)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.save_simple_lpo(p_company,p_project,p_id,p_previous,p_direction,p_quote,p_reference,p_date,p_counterparty,p_description,p_net,p_vat,p_cancel);
revoke all on function erp_private.save_simple_lpo(integer,uuid,uuid,uuid,text,uuid,text,date,text,text,bigint,bigint,boolean),public.erp_save_simple_lpo(integer,uuid,uuid,uuid,text,uuid,text,date,text,text,bigint,bigint,boolean) from public,anon,authenticated,service_role;
grant execute on function erp_private.save_simple_lpo(integer,uuid,uuid,uuid,text,uuid,text,date,text,text,bigint,bigint,boolean),public.erp_save_simple_lpo(integer,uuid,uuid,uuid,text,uuid,text,date,text,text,bigint,bigint,boolean) to authenticated;
commit;
