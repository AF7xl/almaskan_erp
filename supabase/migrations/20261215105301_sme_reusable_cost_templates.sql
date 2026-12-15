-- Reusable internal unit-cost templates; no financial posting.
begin;
create table public.erp_cost_templates (
 id uuid primary key,
 company_id integer not null references public.erp_company(id),
 name text not null check(length(name) between 1 and 150),
 description text not null check(length(description) between 1 and 1500),
 unit text not null check(unit ~ '^[A-Z0-9][A-Z0-9 ./_-]{0,19}$'),
 material_fils bigint not null check(material_fils between 0 and 1000000000),
 labour_fils bigint not null check(labour_fils between 0 and 1000000000),
 transport_fils bigint not null check(transport_fils between 0 and 1000000000),
 subcontract_fils bigint not null check(subcontract_fils between 0 and 1000000000),
 other_fils bigint not null check(other_fils between 0 and 1000000000),
 version integer not null default 1 check(version>0),
 archived boolean not null default false,
 created_by uuid not null,
 updated_by uuid not null,
 updated_at timestamptz not null default now(),
 check(material_fils+labour_fils+transport_fils+subcontract_fils+other_fils between 1 and 1000000000)
);
create unique index erp_cost_templates_active_name on public.erp_cost_templates(company_id,lower(name),unit) where not archived;
alter table public.erp_cost_templates enable row level security;
revoke all on public.erp_cost_templates from public,anon,authenticated,service_role;
grant select on public.erp_cost_templates to authenticated;
create policy cost_template_read on public.erp_cost_templates for select to authenticated using(public.erp_current_live_admin_session(company_id));
create function erp_private.save_cost_template(p_company integer,p_id uuid,p_version integer,p_name text,p_description text,p_unit text,p_rates jsonb,p_archive boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $ct$
declare old public.erp_cost_templates%rowtype; result public.erp_cost_templates%rowtype; rates bigint[]; nm text:=btrim(coalesce(p_name,'')); descr text:=btrim(coalesce(p_description,'')); u text:=btrim(coalesce(p_unit,'')); k text;
begin
 if public.erp_current_live_admin_session(p_company) is distinct from true then raise exception 'Company session denied' using errcode='42501';end if;
 if p_id is null or p_version is null or p_version<0 or p_version>=2147483647 or p_archive is null or length(nm) not between 1 and 150 or length(descr) not between 1 and 1500 or u !~ '^[A-Z0-9][A-Z0-9 ./_-]{0,19}$' or jsonb_typeof(p_rates) is distinct from 'object' or octet_length(p_rates::text)>2000 then raise exception 'Invalid cost template' using errcode='22023';end if;
 if p_rates-'material'-'labour'-'transport'-'subcontract'-'other'<>'{}'::jsonb then raise exception 'Unknown cost fields' using errcode='22023';end if;
 rates:=array[]::bigint[];
 foreach k in array array['material','labour','transport','subcontract','other'] loop
   rates:=array_append(rates,(erp_private.estimate_decimal(p_rates->>k,2,10000000)*100)::bigint);
 end loop;
 if rates[1]+rates[2]+rates[3]+rates[4]+rates[5] not between 1 and 1000000000 then raise exception 'Enter positive valid unit cost' using errcode='22023';end if;
 perform pg_advisory_xact_lock(19225,p_company);
 select * into old from public.erp_cost_templates where id=p_id;
 if found then
   if old.company_id<>p_company then raise exception 'Template unavailable' using errcode='42501';end if;
   if old.version=p_version+1 and old.updated_by=auth.uid() and (old.name,old.description,old.unit,old.material_fils,old.labour_fils,old.transport_fils,old.subcontract_fils,old.other_fils,old.archived) is not distinct from (nm,descr,u,rates[1],rates[2],rates[3],rates[4],rates[5],p_archive) then return to_jsonb(old);end if;
   if old.version<>p_version or old.archived then raise exception 'Template changed; refresh before editing' using errcode='22023';end if;
   if p_archive and (old.name,old.description,old.unit,old.material_fils,old.labour_fils,old.transport_fils,old.subcontract_fils,old.other_fils) is distinct from (nm,descr,u,rates[1],rates[2],rates[3],rates[4],rates[5]) then raise exception 'Archive must preserve costs' using errcode='22023';end if;
   update public.erp_cost_templates set name=nm,description=descr,unit=u,material_fils=rates[1],labour_fils=rates[2],transport_fils=rates[3],subcontract_fils=rates[4],other_fils=rates[5],version=old.version+1,archived=p_archive,updated_by=auth.uid(),updated_at=now() where id=p_id returning * into result;
 else
   if p_version<>0 or p_archive then raise exception 'Template unavailable' using errcode='22023';end if;
   insert into public.erp_cost_templates(id,company_id,name,description,unit,material_fils,labour_fils,transport_fils,subcontract_fils,other_fils,created_by,updated_by) values(p_id,p_company,nm,descr,u,rates[1],rates[2],rates[3],rates[4],rates[5],auth.uid(),auth.uid()) returning * into result;
 end if;
 return to_jsonb(result);
end $ct$;
create function public.erp_save_cost_template(p_company integer,p_id uuid,p_version integer,p_name text,p_description text,p_unit text,p_rates jsonb,p_archive boolean)
returns jsonb language sql security invoker set search_path=pg_catalog
return erp_private.save_cost_template(p_company,p_id,p_version,p_name,p_description,p_unit,p_rates,p_archive);
revoke all on function erp_private.save_cost_template(integer,uuid,integer,text,text,text,jsonb,boolean),public.erp_save_cost_template(integer,uuid,integer,text,text,text,jsonb,boolean) from public,anon,authenticated,service_role;
grant execute on function erp_private.save_cost_template(integer,uuid,integer,text,text,text,jsonb,boolean),public.erp_save_cost_template(integer,uuid,integer,text,text,text,jsonb,boolean) to authenticated;
notify pgrst, 'reload schema';
commit;
