-- Exact CI-verified M19/M20 DDL, installed atomically.
begin;
-- Verified SME module schema.
-- No invoice issuance, tax posting, project accounting or existing LPO migration.

create table public.erp_project_estimates (
 id uuid primary key,
 company_id integer not null references public.erp_company(id),
 project_id uuid not null references public.erp_projects(id) on delete restrict,
 previous_id uuid unique references public.erp_project_estimates(id) on delete restrict,
 revision integer not null check(revision>=1),
 subject text not null check(length(subject) between 1 and 300),
 markup_bps integer not null check(markup_bps between 0 and 100000),
 lines jsonb not null,
 quote_lines jsonb not null,
 section_headers jsonb not null,
 category_fils bigint[] not null,
 cost_fils bigint not null check(cost_fils between 0 and 1000000000000),
 selling_fils bigint not null check(selling_fils between 0 and 1000000000000),
 created_by uuid not null,
 created_at timestamptz not null default now()
);
create index erp_project_estimates_scope on public.erp_project_estimates(company_id,project_id,created_at desc);
create table public.erp_estimate_quote_links (
 estimate_id uuid primary key references public.erp_project_estimates(id) on delete restrict,
 quote_id uuid unique not null references public.erp_quotes(id) on delete restrict,
 company_id integer not null references public.erp_company(id),
 project_id uuid not null references public.erp_projects(id) on delete restrict,
 created_by uuid not null, created_at timestamptz not null default now()
);
alter table public.erp_project_estimates enable row level security;
alter table public.erp_estimate_quote_links enable row level security;
revoke all on public.erp_project_estimates,public.erp_estimate_quote_links from public,anon,authenticated,service_role;
grant select on public.erp_project_estimates,public.erp_estimate_quote_links to authenticated;
create policy estimate_read on public.erp_project_estimates for select to authenticated using(public.erp_current_live_admin_session(company_id));
create policy estimate_link_read on public.erp_estimate_quote_links for select to authenticated using(public.erp_current_live_admin_session(company_id));
-- Strict decimal parser: no scientific notation, sign, NaN or implicit rounding.
create function erp_private.estimate_decimal(p_text text,p_scale integer,p_max numeric)
returns numeric language plpgsql immutable set search_path=pg_catalog as $m19$
declare v numeric;
begin
 if p_text is null or p_text !~ '^[0-9]{1,10}(\.[0-9]{1,3})?$' then raise exception 'Invalid estimate number' using errcode='22023';end if;
 v:=p_text::numeric;
 if scale(v)>p_scale or v>p_max then raise exception 'Estimate number out of range' using errcode='22023';end if;
 return v;
end $m19$;
revoke all on function erp_private.estimate_decimal(text,integer,numeric) from public,anon,authenticated,service_role;
create function erp_private.sme_project_check(p_company integer,p_project uuid)
returns void language plpgsql security invoker set search_path=pg_catalog as $m19$
begin
 if public.erp_current_live_admin_session(p_company) is distinct from true then raise exception 'Company session denied' using errcode='42501';end if;
 perform 1 from public.erp_projects where company_id=p_company and id=p_project and status<>'cancelled' for update;
 if not found or exists(select 1 from public.erp_record_removals where company_id=p_company and entity='erp_projects' and record_id=p_project) then raise exception 'Project unavailable' using errcode='42501';end if;
end $m19$;
revoke all on function erp_private.sme_project_check(integer,uuid) from public,anon,authenticated,service_role;
create function erp_private.save_project_estimate(p_company integer,p_project uuid,p_id uuid,p_previous uuid,p_subject text,p_markup text,p_lines jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $m19$
declare old public.erp_project_estimates%rowtype; rev integer:=1; item jsonb; desc_text text; unit_text text; section_text text; last_section text:=''; q numeric; m integer; rates numeric[]; amounts bigint[]; cats bigint[]:=array[0,0,0,0,0]::bigint[]; rate numeric; selling bigint:=0; cost bigint:=0; line_sale bigint; out_lines jsonb:='[]'; headers jsonb:='[]'; n integer:=0; k integer; result public.erp_project_estimates%rowtype;
begin
 perform erp_private.sme_project_check(p_company,p_project);
 if p_id is null or coalesce(length(btrim(p_subject)),0) not between 1 and 300 or jsonb_typeof(p_lines) is distinct from 'array' or octet_length(p_lines::text)>350000 then raise exception 'Invalid estimate' using errcode='22023';end if;
 if jsonb_array_length(p_lines) not between 1 and 200 then raise exception 'Enter 1 to 200 items' using errcode='22023';end if;
 m:=(erp_private.estimate_decimal(p_markup,2,1000)*100)::integer;
 select * into old from public.erp_project_estimates where id=p_id;
 if found then
  if (old.company_id,old.project_id,old.previous_id,old.subject,old.markup_bps,old.lines,old.created_by) is distinct from (p_company,p_project,p_previous,btrim(p_subject),m,p_lines,auth.uid()) then raise exception 'Estimate request reused with different data' using errcode='22023';end if;
  return to_jsonb(old);
 end if;
 if p_previous is not null then
  select * into old from public.erp_project_estimates where id=p_previous and company_id=p_company and project_id=p_project;
  if not found or exists(select 1 from public.erp_project_estimates where previous_id=p_previous) then raise exception 'Revise latest estimate only' using errcode='22023';end if;
  rev:=old.revision+1;
 end if;
 for item in select value from jsonb_array_elements(p_lines) loop
  if jsonb_typeof(item) is distinct from 'object' or item-'description'-'quantity'-'unit'-'section'-'material'-'labour'-'transport'-'subcontract'-'other'<>'{}'::jsonb then raise exception 'Invalid estimate fields' using errcode='22023';end if;
  desc_text:=btrim(coalesce(item->>'description',''));unit_text:=item->>'unit';section_text:=btrim(coalesce(item->>'section',''));
  if length(desc_text) not between 1 and 1500 or unit_text is null or unit_text !~ '^[A-Z0-9][A-Z0-9 ./_-]{0,19}$' or unit_text<>btrim(unit_text) or length(section_text)>200 then raise exception 'Invalid description, section or unit' using errcode='22023';end if;
  q:=erp_private.estimate_decimal(item->>'quantity',3,1000000);
  if q<=0 or (unit_text in ('NOS','L/S') and q<>trunc(q)) then raise exception 'Invalid quantity' using errcode='22023';end if;
  rates:=array[erp_private.estimate_decimal(item->>'material',2,10000000),erp_private.estimate_decimal(item->>'labour',2,10000000),erp_private.estimate_decimal(item->>'transport',2,10000000),erp_private.estimate_decimal(item->>'subcontract',2,10000000),erp_private.estimate_decimal(item->>'other',2,10000000)];
  rate:=round((rates[1]+rates[2]+rates[3]+rates[4]+rates[5])*(10000+m)/10000,2);
  if rate>10000000 then raise exception 'Selling rate exceeds quotation limit' using errcode='22023';end if;
  for k in 1..5 loop
   line_sale:=round(q*rates[k]*100)::bigint;
   cats[k]:=cats[k]+line_sale;cost:=cost+line_sale;
  end loop;
  selling:=selling+round(q*rate*100)::bigint;
  if cost>1000000000000 or selling>1000000000000 then raise exception 'Estimate exceeds amount limit' using errcode='22023';end if;
  if section_text<>'' and section_text<>last_section then headers:=headers||jsonb_build_array(jsonb_build_object('before',n,'text',section_text));end if;
  last_section:=section_text;n:=n+1;
  out_lines:=out_lines||jsonb_build_array(jsonb_build_object('description',desc_text,'quantity',q,'unit',unit_text,'rate',rate));
 end loop;
 insert into public.erp_project_estimates(id,company_id,project_id,previous_id,revision,subject,markup_bps,lines,quote_lines,section_headers,category_fils,cost_fils,selling_fils,created_by)
 values(p_id,p_company,p_project,p_previous,rev,btrim(p_subject),m,p_lines,out_lines,headers,cats,cost,selling,auth.uid()) returning * into result;
 return to_jsonb(result);
end $m19$;
create function public.erp_save_project_estimate(p_company integer,p_project uuid,p_id uuid,p_previous uuid,p_subject text,p_markup text,p_lines jsonb)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.save_project_estimate(p_company,p_project,p_id,p_previous,p_subject,p_markup,p_lines);
create function erp_private.convert_project_estimate(p_company integer,p_project uuid,p_estimate uuid,p_confirmed boolean)
returns uuid language plpgsql security definer set search_path=pg_catalog as $m19$
declare e public.erp_project_estimates%rowtype; q public.erp_quotes%rowtype; existing uuid;
begin
 perform erp_private.sme_project_check(p_company,p_project);
 if p_confirmed is distinct from true then raise exception 'Confirmation required' using errcode='42501';end if;
 select * into e from public.erp_project_estimates where id=p_estimate and company_id=p_company and project_id=p_project;
 if not found then raise exception 'Estimate unavailable' using errcode='42501';end if;
 select quote_id into existing from public.erp_estimate_quote_links where estimate_id=e.id;
 if found then return existing;end if;
 if e.selling_fils<=0 then raise exception 'Positive selling value required' using errcode='22023';end if;
 insert into public.erp_quotes(company_id,project_id,kind,subject,lines,section_headers)
 values(p_company,p_project,'quotation',e.subject,e.quote_lines,e.section_headers) returning * into q;
 if q.status<>'draft' or q.net_fils<>e.selling_fils then raise exception 'Quotation calculation mismatch' using errcode='22023';end if;
 insert into public.erp_estimate_quote_links(estimate_id,quote_id,company_id,project_id,created_by)
 values(e.id,q.id,p_company,p_project,auth.uid());
 return q.id;
end $m19$;
create function public.erp_convert_project_estimate(p_company integer,p_project uuid,p_estimate uuid,p_confirmed boolean)
returns uuid language sql security invoker set search_path=pg_catalog
return erp_private.convert_project_estimate(p_company,p_project,p_estimate,p_confirmed);
revoke all on function erp_private.save_project_estimate(integer,uuid,uuid,uuid,text,text,jsonb),public.erp_save_project_estimate(integer,uuid,uuid,uuid,text,text,jsonb),erp_private.convert_project_estimate(integer,uuid,uuid,boolean),public.erp_convert_project_estimate(integer,uuid,uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function erp_private.save_project_estimate(integer,uuid,uuid,uuid,text,text,jsonb),public.erp_save_project_estimate(integer,uuid,uuid,uuid,text,text,jsonb),erp_private.convert_project_estimate(integer,uuid,uuid,boolean),public.erp_convert_project_estimate(integer,uuid,uuid,boolean) to authenticated;


-- Verified SME module schema.
-- Records orders, never invoices or expenses. Does not alter existing billing caps.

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
 items jsonb not null check(jsonb_typeof(items)='array'),
 issuer_snapshot jsonb not null,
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
create function erp_private.save_simple_lpo(p_company integer,p_project uuid,p_id uuid,p_previous uuid,p_direction text,p_quote uuid,p_reference text,p_date date,p_counterparty text,p_description text,p_net bigint,p_vat bigint,p_cancel boolean,p_items jsonb default '[]'::jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $m20$
declare old public.erp_project_lpos%rowtype; q public.erp_quotes%rowtype; result public.erp_project_lpos%rowtype; rev integer:=1; ref text; party text; descr text; next_status text; cust uuid; v_order_year integer; next_number bigint; item jsonb; qty numeric; rate numeric; unit_text text; item_desc text; line_fils bigint; sum_fils bigint:=0; normalized jsonb:='[]'::jsonb; issuer jsonb;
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
       v_order_year:=extract(year from p_date)::integer;
       insert into public.erp_lpo_counters(company_id,order_year,last_number) values(p_company,v_order_year,1)
       on conflict on constraint erp_lpo_counters_pkey do update set last_number=public.erp_lpo_counters.last_number+1 returning last_number into next_number;
       ref:='LPO-'||v_order_year::text||'-'||lpad(next_number::text,greatest(4,length(next_number::text)),'0');
     end if;
   elsif p_previous is null and not exists(select 1 from public.erp_project_lpos where id=p_id and company_id=p_company and project_id=p_project and direction='issued') then
     raise exception 'New supplier order number is generated automatically' using errcode='22023';
   end if;
 end if;
 if jsonb_typeof(p_items) is distinct from 'array' or octet_length(p_items::text)>350000 or jsonb_array_length(p_items)>200 then raise exception 'Invalid LPO items' using errcode='22023';end if;
 if p_direction='received' and jsonb_array_length(p_items)<>0 then raise exception 'Received orders use the original customer document' using errcode='22023';end if;
 if p_direction='issued' and jsonb_array_length(p_items)<1 then raise exception 'Enter supplier order items' using errcode='22023';end if;
 for item in select value from jsonb_array_elements(p_items) loop
   if jsonb_typeof(item) is distinct from 'object' or item-'description'-'quantity'-'unit'-'rate'-'amount_fils'<>'{}'::jsonb then raise exception 'Invalid order item fields' using errcode='22023';end if;
   item_desc:=btrim(coalesce(item->>'description',''));unit_text:=item->>'unit';
   if length(item_desc) not between 1 and 1500 or unit_text is null or unit_text !~ '^[A-Z0-9][A-Z0-9 ./_-]{0,19}$' or unit_text<>btrim(unit_text) then raise exception 'Invalid order description or unit' using errcode='22023';end if;
   qty:=erp_private.estimate_decimal(item->>'quantity',3,1000000);
   rate:=erp_private.estimate_decimal(item->>'rate',2,10000000);
   if qty<=0 or (unit_text in ('NOS','L/S') and qty<>trunc(qty)) then raise exception 'Invalid order quantity' using errcode='22023';end if;
   line_fils:=round(qty*rate*100)::bigint;sum_fils:=sum_fils+line_fils;
   if sum_fils>1000000000000 then raise exception 'Order exceeds amount limit' using errcode='22023';end if;
   normalized:=normalized||jsonb_build_array(jsonb_build_object('description',item_desc,'quantity',qty,'unit',unit_text,'rate',rate,'amount_fils',line_fils));
 end loop;
 if p_direction='issued' and sum_fils<>p_net then raise exception 'Order item total mismatch' using errcode='22023';end if;
 select * into old from public.erp_project_lpos where id=p_id;
 if found then
   if (old.company_id,old.project_id,old.previous_id,old.direction,old.quote_id,old.reference,old.order_date,old.counterparty,old.description,old.net_fils,old.vat_fils,old.items,old.status,old.created_by) is distinct from (p_company,p_project,p_previous,p_direction,p_quote,ref,p_date,party,descr,p_net,p_vat,normalized,next_status,auth.uid()) then raise exception 'LPO request reused with different data' using errcode='22023';end if;
   return to_jsonb(old);
 end if;
 if p_previous is not null then
   select * into old from public.erp_project_lpos where id=p_previous and company_id=p_company and project_id=p_project and direction=p_direction;
   if not found or old.status='cancelled' or old.quote_id is distinct from p_quote or exists(select 1 from public.erp_project_lpos where previous_id=p_previous) then raise exception 'Revise latest active order only' using errcode='22023';end if;
   rev:=old.revision+1;
   if p_direction='issued' and old.reference<>ref then raise exception 'Supplier order number cannot change' using errcode='22023';end if;
   if p_cancel and (old.reference,old.order_date,old.counterparty,old.description,old.net_fils,old.vat_fils,old.items) is distinct from (ref,p_date,party,descr,p_net,p_vat,normalized) then raise exception 'Cancellation must preserve order details' using errcode='22023';end if;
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
 select jsonb_build_object('legal_name',c.legal_name,'address',c.address,'trn',c.trn) into issuer from public.erp_company c where c.id=p_company;
 if p_cancel then issuer:=old.issuer_snapshot;end if;
 insert into public.erp_project_lpos(id,company_id,project_id,direction,previous_id,revision,quote_id,reference,order_date,counterparty,description,net_fils,vat_fils,items,issuer_snapshot,status,created_by)
 values(p_id,p_company,p_project,p_direction,p_previous,rev,p_quote,ref,p_date,party,descr,p_net,p_vat,normalized,issuer,next_status,auth.uid()) returning * into result;
 return to_jsonb(result);
end $m20$;
create function public.erp_save_simple_lpo(p_company integer,p_project uuid,p_id uuid,p_previous uuid,p_direction text,p_quote uuid,p_reference text,p_date date,p_counterparty text,p_description text,p_net bigint,p_vat bigint,p_cancel boolean,p_items jsonb default '[]'::jsonb)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.save_simple_lpo(p_company,p_project,p_id,p_previous,p_direction,p_quote,p_reference,p_date,p_counterparty,p_description,p_net,p_vat,p_cancel,p_items);
revoke all on function erp_private.save_simple_lpo(integer,uuid,uuid,uuid,text,uuid,text,date,text,text,bigint,bigint,boolean,jsonb),public.erp_save_simple_lpo(integer,uuid,uuid,uuid,text,uuid,text,date,text,text,bigint,bigint,boolean,jsonb) from public,anon,authenticated,service_role;
grant execute on function erp_private.save_simple_lpo(integer,uuid,uuid,uuid,text,uuid,text,date,text,text,bigint,bigint,boolean,jsonb),public.erp_save_simple_lpo(integer,uuid,uuid,uuid,text,uuid,text,date,text,text,bigint,bigint,boolean,jsonb) to authenticated;
-- Informational reconciliation to an existing material expense, not a second
-- financial entry. Store the expense version to detect future corrections.
create table public.erp_lpo_expense_matches (
 id uuid primary key, company_id integer not null references public.erp_company(id),
 project_id uuid not null references public.erp_projects(id) on delete restrict,
 lpo_id uuid not null references public.erp_project_lpos(id) on delete restrict,
 expense_id uuid not null references public.erp_expenses(id) on delete restrict,
 expense_version integer not null, matched_net_fils bigint not null check(matched_net_fils>0),
 created_by uuid not null, created_at timestamptz not null default now(),
 unique(company_id,project_id,expense_id)
);
alter table public.erp_lpo_expense_matches enable row level security;
revoke all on public.erp_lpo_expense_matches from public,anon,authenticated,service_role;
grant select on public.erp_lpo_expense_matches to authenticated;
create policy lpo_match_read on public.erp_lpo_expense_matches for select to authenticated using(public.erp_current_live_admin_session(company_id));
create function erp_private.match_lpo_expense(p_company integer,p_project uuid,p_id uuid,p_lpo uuid,p_expense uuid,p_version integer,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $m20$
declare ord public.erp_project_lpos%rowtype; exp public.erp_expenses%rowtype; result public.erp_lpo_expense_matches%rowtype; allocated bigint; matched bigint;
begin
 perform erp_private.sme_project_check(p_company,p_project);
 if p_confirmed is distinct from true or p_id is null then raise exception 'Confirmation required' using errcode='42501';end if;
 select * into result from public.erp_lpo_expense_matches where id=p_id;
 if found then
   if (result.company_id,result.project_id,result.lpo_id,result.expense_id,result.expense_version,result.created_by) is distinct from (p_company,p_project,p_lpo,p_expense,p_version,auth.uid()) then raise exception 'Conflicting match request' using errcode='22023';end if;
   return to_jsonb(result);
 end if;
 select * into ord from public.erp_project_lpos where company_id=p_company and project_id=p_project and id=p_lpo and direction='issued' and status='recorded';
 if not found or exists(select 1 from public.erp_project_lpos where previous_id=p_lpo) then raise exception 'Select current supplier order' using errcode='22023';end if;
 select * into exp from public.erp_expenses where company_id=p_company and id=p_expense and kind='material' and not is_void and version=p_version;
 if not found then raise exception 'Expense unavailable or changed' using errcode='22023';end if;
 if lower(btrim(exp.supplier))<>lower(btrim(ord.counterparty)) then raise exception 'Supplier does not match order' using errcode='22023';end if;
 select coalesce(sum((a->>'net_fils')::bigint),0)::bigint into allocated from jsonb_array_elements(exp.allocations) a where a->>'project_id'=p_project::text;
 if exists(select 1 from public.erp_lpo_expense_matches m left join public.erp_expenses e on e.id=m.expense_id and e.company_id=m.company_id where m.lpo_id=p_lpo and (e.id is null or e.is_void or e.version<>m.expense_version)) then raise exception 'Previously matched expense changed; review required' using errcode='22023';end if;
 select coalesce(sum(matched_net_fils),0)::bigint into matched from public.erp_lpo_expense_matches where lpo_id=p_lpo;
 if allocated<=0 or allocated>ord.net_fils-matched then raise exception 'Expense allocation exceeds remaining order value' using errcode='22023';end if;
 if exists(select 1 from public.erp_lpo_expense_matches where company_id=p_company and project_id=p_project and expense_id=p_expense) then raise exception 'Expense allocation already linked' using errcode='22023';end if;
 insert into public.erp_lpo_expense_matches(id,company_id,project_id,lpo_id,expense_id,expense_version,matched_net_fils,created_by)
 values(p_id,p_company,p_project,p_lpo,p_expense,p_version,allocated,auth.uid()) returning * into result;
 return to_jsonb(result);
end $m20$;
create function public.erp_match_lpo_expense(p_company integer,p_project uuid,p_id uuid,p_lpo uuid,p_expense uuid,p_version integer,p_confirmed boolean)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.match_lpo_expense(p_company,p_project,p_id,p_lpo,p_expense,p_version,p_confirmed);
revoke all on function erp_private.match_lpo_expense(integer,uuid,uuid,uuid,uuid,integer,boolean),public.erp_match_lpo_expense(integer,uuid,uuid,uuid,uuid,integer,boolean) from public,anon,authenticated,service_role;
grant execute on function erp_private.match_lpo_expense(integer,uuid,uuid,uuid,uuid,integer,boolean),public.erp_match_lpo_expense(integer,uuid,uuid,uuid,uuid,integer,boolean) to authenticated;


notify pgrst, 'reload schema';
commit;
