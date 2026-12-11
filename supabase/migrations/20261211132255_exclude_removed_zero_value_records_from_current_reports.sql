begin;
CREATE OR REPLACE FUNCTION public.erp_financial_report(p_company integer, p_start date, p_end date)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
with authorized as (
 select id from public.erp_company where id=p_company and p_start is not null and p_end is not null
 and p_start<=p_end and p_end-p_start<=731 and p_end<=(now() at time zone 'Asia/Dubai')::date
), approved as (
 select distinct on(q.family_id) q.id,q.family_id,q.project_id,q.kind,q.net_fils,q.total_fils
 from public.erp_quotes q join authorized a on a.id=q.company_id
 where q.status='approved' order by q.family_id,q.revision desc
), inv as (
 select i.event_id as id,i.project_id,i.kind,i.net_fils,i.vat_fils,i.total_fils,i.day,original.quote_id is not null as linked
 from public.erp_invoice_movements i join authorized a on a.id=i.company_id join public.erp_invoices original on original.company_id=i.company_id and original.id=i.invoice_id
), rec as (
 select r.event_id as id,r.customer_id,r.amount_fils,r.day from public.erp_receipt_movements r join authorized a on a.id=r.company_id
), exp as (
 select e.id,e.kind,e.net_fils,e.vat_fils,e.gross_fils,e.recoverable_vat_fils,e.gross_fils-e.recoverable_vat_fils as cost_fils,
 e.unallocated_net_fils+e.unallocated_vat_fils-e.unallocated_recoverable_fils as unallocated_cost_fils,e.expense_date as day
 from public.erp_expenses e join authorized a on a.id=e.company_id where not e.is_void
), allocation as (
 select l.project_id,l.invoice_id,l.receipt_id,l.amount_fils,l.effective_date as day
 from public.erp_allocations l join authorized a on a.id=l.company_id
), project_cost as (
 select l.project_id,l.cost_fils from public.erp_project_material_costs l join authorized a on a.id=l.company_id
), p_contract as (
 select project_id,sum(net_fils) contract_net_fils,sum(total_fils) contract_gross_fils,
 coalesce(sum(net_fils) filter(where kind='variation'),0) variation_net_fils from approved group by project_id
), p_invoice as (
 select project_id,sum(net_fils) billed_net_fils,sum(total_fils) billed_gross_fils,sum(net_fils) filter(where linked) linked_net_fils from inv group by project_id
), p_paid as (
 select project_id,sum(amount_fils) allocated_fils from allocation group by project_id
), p_cost as (
 select project_id,sum(cost_fils) material_cost_fils from project_cost group by project_id
), project_report as (
 select p.id,p.project_number,p.name,p.status,c.name as customer,p.customer_id,
 exists(select 1 from public.erp_record_removals r where r.company_id=p.company_id and ((r.entity='erp_projects' and r.record_id=p.id) or (r.entity='erp_customers' and r.record_id=p.customer_id))) as removed,
 coalesce(q.contract_net_fils,0)::bigint as contract_net_fils,coalesce(q.contract_gross_fils,0)::bigint as contract_gross_fils,
 coalesce(q.variation_net_fils,0)::bigint as variation_net_fils,coalesce(i.billed_net_fils,0)::bigint as billed_net_fils,
 coalesce(i.billed_gross_fils,0)::bigint as billed_gross_fils,coalesce(a.allocated_fils,0)::bigint as allocated_fils,
 (coalesce(i.billed_gross_fils,0)-coalesce(a.allocated_fils,0))::bigint as outstanding_fils,
 (coalesce(q.contract_net_fils,0)-coalesce(i.linked_net_fils,0))::bigint as unbilled_net_fils,
 coalesce(e.material_cost_fils,0)::bigint as material_cost_fils,
 (coalesce(i.billed_net_fils,0)-coalesce(e.material_cost_fils,0))::bigint as billed_material_margin_fils
 from public.erp_projects p join authorized x on x.id=p.company_id join public.erp_customers c on c.id=p.customer_id and c.company_id=p.company_id
 left join p_contract q on q.project_id=p.id left join p_invoice i on i.project_id=p.id
 left join p_paid a on a.project_id=p.id left join p_cost e on e.project_id=p.id
), customer_report as (
 select c.id,c.name,
 exists(select 1 from public.erp_record_removals r where r.company_id=c.company_id and r.entity='erp_customers' and r.record_id=c.id) as removed,
 coalesce(i.billed,0)::bigint as billed_gross_fils,coalesce(r.received,0)::bigint as received_fils,
 coalesce(i.paid,0)::bigint as allocated_fils,(coalesce(i.billed,0)-coalesce(i.paid,0))::bigint as invoice_outstanding_fils,
 (coalesce(r.received,0)-coalesce(i.paid,0))::bigint as credit_fils,
 (coalesce(i.billed,0)-coalesce(r.received,0))::bigint as account_balance_fils
 from public.erp_customers c join authorized x on x.id=c.company_id
 left join lateral(select sum(b.effective_total_fils) billed,sum(b.paid_fils) paid from public.erp_invoice_balances b where b.company_id=c.company_id and b.customer_id=c.id) i on true
 left join lateral(select sum(r.amount_fils) received from rec r where r.customer_id=c.id) r on true
), pi as (select * from inv where day between p_start and p_end),
 pr as (select * from rec where day between p_start and p_end),
 pe as (select * from exp where day between p_start and p_end),
 month_series as (select generate_series(date_trunc('month',p_start::timestamp),date_trunc('month',p_end::timestamp),interval '1 month')::date as month from authorized),
 monthly as (
 select m.month,
 coalesce((select sum(net_fils) from pi where date_trunc('month',day::timestamp)::date=m.month),0)::bigint as billed_net_fils,
 coalesce((select sum(amount_fils) from pr where date_trunc('month',day::timestamp)::date=m.month),0)::bigint as received_fils,
 coalesce((select sum(cost_fils) from pe where date_trunc('month',day::timestamp)::date=m.month),0)::bigint as expense_cost_fils
 from month_series m
)
select case when not exists(select 1 from authorized) then null else jsonb_build_object(
 'company_id',p_company,'start',p_start,'end',p_end,'generated_at',now(),
 'current',(select jsonb_build_object(
 'project_count',count(*) filter(where not removed),'ongoing_count',count(*) filter(where not removed and status='ongoing'),
 'contract_net_fils',coalesce(sum(contract_net_fils),0),'contract_gross_fils',coalesce(sum(contract_gross_fils),0),
 'billed_net_fils',coalesce(sum(billed_net_fils),0),'billed_gross_fils',coalesce(sum(billed_gross_fils),0),
 'allocated_fils',coalesce(sum(allocated_fils),0),'outstanding_fils',coalesce(sum(outstanding_fils),0),
 'unbilled_net_fils',coalesce(sum(unbilled_net_fils),0),'material_cost_fils',coalesce(sum(material_cost_fils),0),
 'received_fils',(select coalesce(sum(amount_fils),0) from rec),
 'credit_fils',(select coalesce(sum(amount_fils),0) from rec)-(select coalesce(sum(amount_fils),0) from allocation),
 'unallocated_material_cost_fils',(select coalesce(sum(unallocated_cost_fils),0) from exp where kind='material')
 ) from project_report),
 'period',jsonb_build_object(
 'billed_net_fils',(select coalesce(sum(net_fils),0) from pi),'billed_gross_fils',(select coalesce(sum(total_fils),0) from pi),
 'received_fils',(select coalesce(sum(amount_fils),0) from pr),
 'admin_cost_fils',(select coalesce(sum(cost_fils),0) from pe where kind='admin'),
 'material_purchase_cost_fils',(select coalesce(sum(cost_fils),0) from pe where kind='material'),
 'expense_gross_fils',(select coalesce(sum(gross_fils),0) from pe),
 'recorded_result_fils',(select coalesce(sum(net_fils),0) from pi)-(select coalesce(sum(cost_fils),0) from pe),
 'invoice_vat_fils',(select coalesce(sum(vat_fils),0) from pi where kind='invoice'),
 'tax_invoice_vat_fils',(select coalesce(sum(vat_fils),0) from pi where kind='tax_invoice'),
 'purchase_vat_fils',(select coalesce(sum(vat_fils),0) from pe),
 'marked_recoverable_vat_fils',(select coalesce(sum(recoverable_vat_fils),0) from pe)
 ),
 'projects',coalesce((select jsonb_agg(to_jsonb(p) order by p.project_number) from project_report p where not p.removed or p.contract_net_fils<>0 or p.contract_gross_fils<>0 or p.billed_net_fils<>0 or p.billed_gross_fils<>0 or p.allocated_fils<>0 or p.material_cost_fils<>0),'[]'::jsonb),
 'customers',coalesce((select jsonb_agg(to_jsonb(c) order by c.name,c.id) from customer_report c where not c.removed or c.billed_gross_fils<>0 or c.received_fils<>0 or c.allocated_fils<>0 or exists(select 1 from project_report p where p.customer_id=c.id and (p.contract_net_fils<>0 or p.contract_gross_fils<>0 or p.billed_net_fils<>0 or p.billed_gross_fils<>0 or p.allocated_fils<>0 or p.material_cost_fils<>0))),'[]'::jsonb),
 'months',coalesce((select jsonb_agg(to_jsonb(m) order by m.month) from monthly m),'[]'::jsonb)
 ) end;
$function$
;
commit;
