-- M19/M20 candidate. Apply only in disposable CI until all acceptance tests pass.
-- No invoice issuance, tax posting, project accounting or existing LPO migration.
begin;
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
commit;
