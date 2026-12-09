begin;
create table public.erp_quotes (
 id uuid primary key default gen_random_uuid(), company_id integer not null, project_id uuid not null,
 kind text not null check(kind in ('quotation','variation')), previous_id uuid, family_id uuid not null,
 revision integer not null default 0 check(revision>=0), base_number text, quote_number text,
 status text not null default 'draft' check(status in ('draft','issued','approved','rejected')),
 subject text not null check(length(trim(subject)) between 1 and 250), attention text not null default '',
 introduction text not null default '', notes text not null default '', terms text not null default '', lines jsonb not null,
 discount_kind text not null default 'none' check(discount_kind in ('none','amount','percent')),
 discount_value numeric(16,2) not null default 0 check(discount_value>=0),
 subtotal_fils bigint not null default 0, discount_fils bigint not null default 0, net_fils bigint not null default 0,
 vat_fils bigint not null default 0, total_fils bigint not null default 0,
 company_snapshot jsonb, customer_snapshot jsonb, project_snapshot jsonb, issued_at timestamptz,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(), version integer not null default 1,
 foreign key(company_id,project_id) references public.erp_projects(company_id,id) on delete restrict,
 unique(company_id,id), unique(company_id,quote_number), unique(family_id,revision), unique(previous_id),
 foreign key(company_id,previous_id) references public.erp_quotes(company_id,id) on delete restrict,
 check(net_fils=subtotal_fils-discount_fils and total_fils=net_fils+vat_fils and net_fils>=0)
);
create index erp_quotes_project_idx on public.erp_quotes(company_id,project_id);
create function erp_private.quote_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare
 prev public.erp_quotes%rowtype; item jsonb; normalized jsonb:='[]'::jsonb;
 qty numeric; rate numeric; gross bigint; sum_gross bigint:=0;
 discount bigint; allocated bigint:=0; allocation bigint; cumulative bigint:=0;
 result_lines jsonb:='[]'::jsonb; unit text; descr text; n integer:=0;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then
  raise exception 'Company access denied' using errcode='42501';
 end if;
 if tg_op='INSERT' then
  if new.status<>'draft' then raise exception 'New quotation must be a draft'; end if;
  if new.previous_id is null then new.family_id:=new.id; new.revision:=0;
  else
   select * into prev from public.erp_quotes where id=new.previous_id and company_id=new.company_id for update;
   if not found or prev.project_id<>new.project_id or prev.kind<>new.kind or prev.status not in ('issued','approved','rejected') then raise exception 'Invalid revision source'; end if;
   new.family_id:=prev.family_id; new.revision:=prev.revision+1; new.base_number:=prev.base_number;
   if exists(select 1 from public.erp_quotes where family_id=prev.family_id and revision>prev.revision) then raise exception 'Revise latest version only'; end if;
  end if;
 else
  if new.id<>old.id or new.company_id<>old.company_id or new.project_id<>old.project_id or new.family_id<>old.family_id or new.kind<>old.kind or new.previous_id is distinct from old.previous_id then raise exception 'Immutable identity'; end if;
  new.version:=old.version+1;
  if old.status<>'draft' then
   if (new.subject,new.attention,new.introduction,new.notes,new.terms,new.lines,new.discount_kind,new.discount_value) is distinct from (old.subject,old.attention,old.introduction,old.notes,old.terms,old.lines,old.discount_kind,old.discount_value) then raise exception 'Issued content is immutable'; end if;
   if not (old.status='issued' and new.status in ('approved','rejected')) then raise exception 'Invalid status change'; end if;
   if exists(select 1 from public.erp_quotes where family_id=old.family_id and revision>old.revision) then raise exception 'Act on latest revision'; end if;
   new.updated_at:=now(); return new;
  end if;
  if new.status not in ('draft','issued') then raise exception 'Invalid draft transition'; end if;
 end if;
 if jsonb_typeof(new.lines) is distinct from 'array' or jsonb_array_length(new.lines) not between 1 and 200 then raise exception 'Enter 1 to 200 quotation items'; end if;
 for item in select value from jsonb_array_elements(new.lines) loop
  descr:=trim(coalesce(item->>'description','')); unit:=item->>'unit';
  if length(descr) not between 1 and 1500 or unit is null or unit not in ('SQM','RM','NOS','L/S') then raise exception 'Invalid description or unit'; end if;
  qty:=(item->>'quantity')::numeric; rate:=(item->>'rate')::numeric;
  if qty is null or rate is null or qty<=0 or qty>1000000 or rate<0 or rate>10000000 or qty<>round(qty,3) or rate<>round(rate,2) or (unit in ('NOS','L/S') and qty<>trunc(qty)) then raise exception 'Invalid quantity or rate'; end if;
  gross:=round(qty*rate*100)::bigint; sum_gross:=sum_gross+gross; n:=n+1;
  normalized:=normalized||jsonb_build_array(jsonb_build_object('line_no',n,'description',descr,'unit',unit,'quantity',qty,'rate',rate,'gross_fils',gross));
 end loop;
 if sum_gross>1000000000000 then raise exception 'Quotation exceeds supported maximum'; end if;
 if new.discount_kind='none' then
  if new.discount_value<>0 then raise exception 'No-discount value must be zero'; end if; discount:=0;
 elsif new.discount_kind='percent' then
  if new.discount_value>100 then raise exception 'Discount above 100 percent'; end if;
  discount:=round(sum_gross::numeric*new.discount_value/100)::bigint;
 else discount:=round(new.discount_value*100)::bigint;
 end if;
 if discount>sum_gross then raise exception 'Discount exceeds subtotal'; end if;
 for item in select value from jsonb_array_elements(normalized) loop
  gross:=(item->>'gross_fils')::bigint; cumulative:=cumulative+gross;
  allocation:=case when sum_gross=0 then 0 else round(discount::numeric*cumulative/sum_gross)::bigint-allocated end;
  allocated:=allocated+allocation;
  result_lines:=result_lines||jsonb_build_array(item||jsonb_build_object('discount_fils',allocation,'net_fils',gross-allocation));
 end loop;
 new.lines:=result_lines; new.subtotal_fils:=sum_gross;new.discount_fils:=discount;
 new.net_fils:=sum_gross-discount;new.vat_fils:=round(new.net_fils::numeric*0.05)::bigint;new.total_fils:=new.net_fils+new.vat_fils;
 if new.status='issued' then
  if new.net_fils<=0 then raise exception 'Issued quotation must have positive value'; end if;
  if new.revision=0 then new.base_number:=erp_private.allocate_document_number(new.company_id,'quotation',extract(year from now() at time zone 'Asia/Dubai')::int); end if;
  new.quote_number:=new.base_number||case when new.revision=0 then '' else '-R'||new.revision::text end;
  select to_jsonb(c) into new.company_snapshot from public.erp_company c where c.id=new.company_id;
  select to_jsonb(p),to_jsonb(c) into new.project_snapshot,new.customer_snapshot from public.erp_projects p join public.erp_customers c on c.id=p.customer_id and c.company_id=p.company_id where p.id=new.project_id and p.company_id=new.company_id;
  if new.project_snapshot is null or new.customer_snapshot is null then raise exception 'Missing project or customer'; end if;
  new.issued_at:=now();
 end if;
 new.updated_at:=now(); return new;
end;
$$;
revoke all on function erp_private.quote_guard() from public,anon,authenticated;
create trigger erp_quotes_guard before insert or update on public.erp_quotes for each row execute function erp_private.quote_guard();
alter table public.erp_quotes enable row level security;
revoke all on public.erp_quotes from public,anon,authenticated;
grant select,insert(id,company_id,project_id,kind,previous_id,subject,attention,introduction,notes,terms,lines,discount_kind,discount_value),update(subject,attention,introduction,notes,terms,lines,discount_kind,discount_value,status) on public.erp_quotes to authenticated;
grant select,insert,update,delete on public.erp_quotes to service_role;
create policy quote_read on public.erp_quotes for select to authenticated using (exists(select 1 from public.erp_company_access a where a.company_id=erp_quotes.company_id and a.user_id=(select auth.uid())));
create policy quote_create on public.erp_quotes for insert to authenticated with check (exists(select 1 from public.erp_company_access a where a.company_id=erp_quotes.company_id and a.user_id=(select auth.uid())));
create policy quote_update on public.erp_quotes for update to authenticated using (exists(select 1 from public.erp_company_access a where a.company_id=erp_quotes.company_id and a.user_id=(select auth.uid()))) with check (exists(select 1 from public.erp_company_access a where a.company_id=erp_quotes.company_id and a.user_id=(select auth.uid())));
commit;
