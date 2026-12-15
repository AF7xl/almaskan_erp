-- Candidate: immutable, company-scoped header assets for commercial PDFs.
begin;
alter table public.erp_document_designs add column letterhead_path text;
alter table public.erp_document_designs add constraint erp_design_letterhead_path_check check(
 letterhead_path is null or (kind in ('quotation','variation','invoice','tax_invoice','lpo')
 and split_part(letterhead_path,'/',1)=company_id::text
 and letterhead_path ~ '^[1-9][0-9]{0,8}/letterhead/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.]png$'));
grant update(letterhead_path) on public.erp_document_designs to authenticated;
-- Do not broaden existing logo, signature or stamp access.
create policy erp_letterhead_insert on storage.objects for insert to authenticated with check(
 bucket_id='erp-company-assets' and case when name ~ '^[1-9][0-9]{0,8}/letterhead/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.]png$'
 then public.erp_current_live_admin_session(split_part(name,'/',1)::integer) else false end);
create policy erp_letterhead_read on storage.objects for select to authenticated using(
 bucket_id='erp-company-assets' and case when name ~ '^[1-9][0-9]{0,8}/letterhead/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.]png$'
 then public.erp_current_live_admin_session(split_part(name,'/',1)::integer) else false end);
-- Verify that a referenced object exists in this company's immutable asset namespace.
create function erp_private.check_letterhead_object() returns trigger language plpgsql security definer set search_path=pg_catalog as $$
begin
 if new.letterhead_path is not null and split_part(new.letterhead_path,'/',1)<>new.company_id::text then
   raise exception 'Invalid letterhead reference' using errcode='22023';
 end if;
 if new.letterhead_path is not null and not exists(select 1 from storage.objects where bucket_id='erp-company-assets' and name=new.letterhead_path) then
   raise exception 'Letterhead asset missing' using errcode='22023';
 end if;
 return new;
end $$;
revoke all on function erp_private.check_letterhead_object() from public,anon,authenticated,service_role;
create trigger check_letterhead_object before insert or update of letterhead_path on public.erp_document_designs for each row execute function erp_private.check_letterhead_object();
create or replace function erp_private.capture_document_design() returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare k text; p public.erp_document_designs%rowtype;
begin
 if tg_table_name='erp_receipts' then
   k:='receipt';
 elsif tg_table_name='erp_project_lpos' then
   if new.direction<>'issued' or new.status<>'recorded' then return new; end if;
   k:='lpo';
 else
   if new.status<>'issued' then return new;end if;
   if tg_op='UPDATE' then
     if old.status is distinct from 'draft' then return new;end if;
   end if;
   k:=new.kind;
 end if;
 if k not in ('quotation','variation','invoice','tax_invoice','lpo','receipt') then return new;end if;
 select * into p from public.erp_document_designs where company_id=new.company_id and kind=k;
 insert into public.erp_document_design_snapshots(company_id,kind,document_id,design)
 values(new.company_id,k,new.id,jsonb_build_object('version',1,'preset',coalesce(p.preset,'classic'),'accent',coalesce(p.accent,12920103)) || case when p.letterhead_path is null then '{}'::jsonb else jsonb_build_object('letterhead_path',p.letterhead_path) end)
 on conflict do nothing;
 return new;
end $$;

notify pgrst, 'reload schema';
commit;
