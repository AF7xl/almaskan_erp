begin;
do $$begin
 if exists(select 1 from storage.objects where bucket_id='erp-company-assets' and name !~ '^[12]/(logo|stamp|signature)/[0-9a-f-]{36}\.png$') then raise exception 'Legacy company assets require explicit migration';end if;
end$$;
drop policy erp_company_assets_update on storage.objects;
alter policy erp_company_assets_read on storage.objects using (bucket_id='erp-company-assets' and storage.objects.name ~ '^[12]/(logo|stamp|signature)/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.png$' and exists(select 1 from public.erp_company_access a where a.company_id::text=split_part(storage.objects.name,'/',1) and a.user_id=(select auth.uid())));
alter policy erp_company_assets_create on storage.objects with check (bucket_id='erp-company-assets' and storage.objects.name ~ '^[12]/(logo|stamp|signature)/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.png$' and exists(select 1 from public.erp_company_access a where a.company_id::text=split_part(storage.objects.name,'/',1) and a.user_id=(select auth.uid())));
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('erp-issued-pdfs','erp-issued-pdfs',false,15728640,array['application/pdf']);
create policy erp_issued_pdf_read on storage.objects for select to authenticated using (bucket_id='erp-issued-pdfs' and storage.objects.name ~ '^[12]/(quote|invoice|receipt)/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.pdf$' and (
 (split_part(storage.objects.name,'/',2)='quote' and exists(select 1 from public.erp_quotes q where q.company_id::text=split_part(storage.objects.name,'/',1) and q.id::text||'.pdf'=split_part(storage.objects.name,'/',3) and q.issued_at is not null))
 or (split_part(storage.objects.name,'/',2)='invoice' and exists(select 1 from public.erp_invoices i where i.company_id::text=split_part(storage.objects.name,'/',1) and i.id::text||'.pdf'=split_part(storage.objects.name,'/',3) and i.status='issued'))
 or (split_part(storage.objects.name,'/',2)='receipt' and exists(select 1 from public.erp_receipts r where r.company_id::text=split_part(storage.objects.name,'/',1) and r.id::text||'.pdf'=split_part(storage.objects.name,'/',3)))
));
create policy erp_issued_pdf_create on storage.objects for insert to authenticated with check (bucket_id='erp-issued-pdfs' and storage.objects.name ~ '^[12]/(quote|invoice|receipt)/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.pdf$' and (
 (split_part(storage.objects.name,'/',2)='quote' and exists(select 1 from public.erp_quotes q where q.company_id::text=split_part(storage.objects.name,'/',1) and q.id::text||'.pdf'=split_part(storage.objects.name,'/',3) and q.issued_at is not null))
 or (split_part(storage.objects.name,'/',2)='invoice' and exists(select 1 from public.erp_invoices i where i.company_id::text=split_part(storage.objects.name,'/',1) and i.id::text||'.pdf'=split_part(storage.objects.name,'/',3) and i.status='issued'))
 or (split_part(storage.objects.name,'/',2)='receipt' and exists(select 1 from public.erp_receipts r where r.company_id::text=split_part(storage.objects.name,'/',1) and r.id::text||'.pdf'=split_part(storage.objects.name,'/',3)))
));
create function public.erp_current_document_assets(p_company integer) returns jsonb language sql stable security invoker set search_path='' as $$
 select case when not exists(select 1 from public.erp_company c where c.id=p_company) then null else coalesce((
  select jsonb_object_agg(slot,name) from (
   select distinct on(split_part(o.name,'/',2)) split_part(o.name,'/',2) slot,o.name
   from storage.objects o where o.bucket_id='erp-company-assets' and split_part(o.name,'/',1)=p_company::text
   and o.name ~ '^[12]/(logo|stamp|signature)/[0-9a-f-]{36}\.png$'
   order by split_part(o.name,'/',2),o.created_at desc,o.id desc
  ) versions
 ),'{}'::jsonb) end;
$$;
revoke all on function public.erp_current_document_assets(integer) from public,anon,authenticated;
grant execute on function public.erp_current_document_assets(integer) to authenticated;
create function erp_private.snapshot_document_assets() returns trigger language plpgsql security definer set search_path='' as $$
declare assets jsonb;
begin
 if tg_table_name<>'erp_receipts' then
  if tg_op<>'UPDATE' then return new;end if;
  if old.status<>'draft' or new.status<>'issued' then return new;end if;
 end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=new.company_id and a.user_id=(select auth.uid()) and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 assets:=public.erp_current_document_assets(new.company_id);
 new.company_snapshot:=new.company_snapshot||jsonb_build_object('document_assets',coalesce(assets,'{}'::jsonb));
 return new;
end;
$$;
revoke all on function erp_private.snapshot_document_assets() from public,anon,authenticated;
create trigger erp_quotes_snapshot_assets before update on public.erp_quotes for each row execute function erp_private.snapshot_document_assets();
create trigger erp_invoices_snapshot_assets before update on public.erp_invoices for each row execute function erp_private.snapshot_document_assets();
create trigger erp_receipt_snapshot_assets before insert on public.erp_receipts for each row execute function erp_private.snapshot_document_assets();
commit;
