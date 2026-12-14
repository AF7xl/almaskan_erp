begin;
CREATE OR REPLACE FUNCTION public.erp_list_incoming_workspace(p_company integer, p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare rows jsonb;
begin
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then raise exception 'Company access denied' using errcode='42501';end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.received_at desc,x.id desc),'[]'::jsonb) into rows from (
 select d.id,d.company_id,d.supplier_name,d.supplier_trn,d.invoice_number,d.issue_date,d.due_date,d.net_fils,d.vat_fils,d.total_fils,d.evidence_sha256,d.received_at,case when p.document_id is not null then 'posted' when v.document_id is not null then 'vat_reviewed' else coalesce(r.decision,'pending_review') end as status,r.reviewed_at,r.project_id,v.recoverable_fils,p.expense_id,
 exists(select 1 from public.erp_expenses e where e.company_id=d.company_id and e.id is distinct from p.expense_id and lower(btrim(e.invoice_reference))=lower(btrim(d.invoice_number)) and (e.supplier_trn=d.supplier_trn or lower(btrim(e.supplier))=lower(btrim(d.supplier_name)))) as possible_existing_expense
 from public.erp_incoming_documents d left join public.erp_incoming_reviews r on r.document_id=d.id and r.company_id=d.company_id left join public.erp_incoming_vat_reviews v on v.document_id=d.id and v.company_id=d.company_id left join public.erp_incoming_postings p on p.document_id=d.id and p.company_id=d.company_id where d.company_id=p_company order by d.received_at desc,d.id desc limit 51) x;
 return jsonb_build_object('company_id',p_company,'environment','live','send_enabled',false,'financial_posted',false,'sync_enabled',false,'review_enabled',false,'truncated',jsonb_array_length(rows)>50,'rows',(select coalesce(jsonb_agg(value order by ordinality),'[]'::jsonb) from jsonb_array_elements(rows) with ordinality where ordinality<=50));
end $function$
;
revoke all on function public.erp_list_incoming_workspace(integer,uuid) from public,anon,authenticated,service_role;
grant execute on function public.erp_list_incoming_workspace(integer,uuid) to service_role;
commit;