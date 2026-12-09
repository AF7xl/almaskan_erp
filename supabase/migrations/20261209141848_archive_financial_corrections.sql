begin;
alter policy erp_issued_pdf_read on storage.objects using (bucket_id='erp-issued-pdfs' and storage.objects.name ~ '^[12]/(quote|invoice|receipt|credit|receipt-correction)/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.pdf$' and (
 (split_part(storage.objects.name,'/',2)='quote' and exists(select 1 from public.erp_quotes q where q.company_id::text=split_part(storage.objects.name,'/',1) and q.id::text||'.pdf'=split_part(storage.objects.name,'/',3) and q.issued_at is not null))
 or (split_part(storage.objects.name,'/',2)='invoice' and exists(select 1 from public.erp_invoices i where i.company_id::text=split_part(storage.objects.name,'/',1) and i.id::text||'.pdf'=split_part(storage.objects.name,'/',3) and i.status='issued'))
 or (split_part(storage.objects.name,'/',2)='receipt' and exists(select 1 from public.erp_receipts r where r.company_id::text=split_part(storage.objects.name,'/',1) and r.id::text||'.pdf'=split_part(storage.objects.name,'/',3)))
 or (split_part(storage.objects.name,'/',2)='credit' and exists(select 1 from public.erp_invoice_credits c where c.company_id::text=split_part(storage.objects.name,'/',1) and c.id::text||'.pdf'=split_part(storage.objects.name,'/',3)))
 or (split_part(storage.objects.name,'/',2)='receipt-correction' and exists(select 1 from public.erp_receipt_corrections c where c.company_id::text=split_part(storage.objects.name,'/',1) and c.id::text||'.pdf'=split_part(storage.objects.name,'/',3)))
));
alter policy erp_issued_pdf_create on storage.objects with check (bucket_id='erp-issued-pdfs' and storage.objects.name ~ '^[12]/(quote|invoice|receipt|credit|receipt-correction)/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.pdf$' and (
 (split_part(storage.objects.name,'/',2)='quote' and exists(select 1 from public.erp_quotes q where q.company_id::text=split_part(storage.objects.name,'/',1) and q.id::text||'.pdf'=split_part(storage.objects.name,'/',3) and q.issued_at is not null))
 or (split_part(storage.objects.name,'/',2)='invoice' and exists(select 1 from public.erp_invoices i where i.company_id::text=split_part(storage.objects.name,'/',1) and i.id::text||'.pdf'=split_part(storage.objects.name,'/',3) and i.status='issued'))
 or (split_part(storage.objects.name,'/',2)='receipt' and exists(select 1 from public.erp_receipts r where r.company_id::text=split_part(storage.objects.name,'/',1) and r.id::text||'.pdf'=split_part(storage.objects.name,'/',3)))
 or (split_part(storage.objects.name,'/',2)='credit' and exists(select 1 from public.erp_invoice_credits c where c.company_id::text=split_part(storage.objects.name,'/',1) and c.id::text||'.pdf'=split_part(storage.objects.name,'/',3)))
 or (split_part(storage.objects.name,'/',2)='receipt-correction' and exists(select 1 from public.erp_receipt_corrections c where c.company_id::text=split_part(storage.objects.name,'/',1) and c.id::text||'.pdf'=split_part(storage.objects.name,'/',3)))
));
commit;
