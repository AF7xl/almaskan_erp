begin;
alter table public.erp_wafeq_contract_samples
 add column xml_status text not null default 'pending' check(xml_status in ('pending','matched','mismatch','unavailable')),
 add column xml_checked_at timestamptz,
 add column xml_sha256 text check(xml_sha256 is null or xml_sha256 ~ '^[0-9a-f]{64}$'),
 add column xml_result jsonb check(xml_result is null or jsonb_typeof(xml_result)='object'),
 add constraint contract_xml_evidence_guard check(
   (xml_status='pending' and xml_checked_at is null and xml_sha256 is null and xml_result is null)
   or (status='accepted' and xml_status<>'pending' and xml_checked_at is not null and xml_result is not null
       and (xml_status not in ('matched','mismatch') or xml_sha256 is not null))
 );
grant update(xml_status,xml_checked_at,xml_sha256,xml_result) on public.erp_wafeq_contract_samples to service_role;

-- Convert exactly one nonnegative decimal AED amount to fils; never round.
create function public.erp_wafeq_xml_fils(p_values text[]) returns bigint
language sql immutable security invoker set search_path=pg_catalog
as $fn$
 select case when cardinality(p_values)=1 and p_values[1] ~ '^[0-9]{1,10}(\.[0-9]{1,2})?$'
 then (p_values[1]::numeric*100)::bigint else null end
$fn$;
revoke all on function public.erp_wafeq_xml_fils(text[]) from public,anon,authenticated;
grant execute on function public.erp_wafeq_xml_fils(text[]) to service_role;

-- Restricted fixture verifier: one standard-rated AED service line, no
-- allowances/prepayment, ordinary VAT identifiers, exact preceding references.
-- No DTD, no external entity expansion, no dynamic XPath derived from XML.
create function public.erp_verify_wafeq_contract_xml(p_xml text,p_expected jsonb) returns jsonb
language plpgsql security invoker set search_path=pg_catalog
as $fn$
declare
 d xml;
 ns text[][]:=array[
  array['i','urn:oasis:names:specification:ubl:schema:xsd:Invoice-2'],
  array['c','urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2'],
  array['a','urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2'],
  array['s','http://www.unece.org/cefact/namespaces/StandardBusinessDocumentHeader']
 ];
 root text;
 inv xml;
 money xml;
 taxes xml;
 breakdown xml;
 line xml;
 supplier xml;
 buyer xml;
 ref xml;
 actual_refs jsonb:='[]'::jsonb;
 expected_refs jsonb;
 net bigint; tax bigint; gross bigint; payable bigint;
 checks jsonb;
 good boolean;
begin
 if p_xml is null or octet_length(p_xml)>262144 or p_xml ~* '<![[:space:]]*(DOCTYPE|ENTITY)' or not xml_is_well_formed_document(p_xml) then
   return jsonb_build_object('status','unavailable','reason','invalid_or_unsafe_xml');
 end if;
 d:=xmlparse(document p_xml);
 if cardinality(xpath('/i:Invoice',d,ns))=1 then
   inv:=d;
 elsif cardinality(xpath('/s:StandardBusinessDocument/i:Invoice',d,ns))=1 then
   -- XPath returns the selected element with its in-scope namespace declarations.
   inv:=(xpath('/s:StandardBusinessDocument/i:Invoice',d,ns))[1];
 else return jsonb_build_object('status','unavailable','reason','unexpected_document_root'); end if;
 root:='/i:Invoice';
 if cardinality(xpath(root||'/a:LegalMonetaryTotal',inv,ns))<>1
 or cardinality(xpath(root||'/a:TaxTotal[a:TaxSubtotal]',inv,ns))<>1
 or cardinality(xpath(root||'/a:TaxTotal/a:TaxSubtotal',inv,ns))<>1
 or cardinality(xpath(root||'/a:InvoiceLine',inv,ns))<>1
 or cardinality(xpath(root||'/a:AccountingSupplierParty/a:Party',inv,ns))<>1
 or cardinality(xpath(root||'/a:AccountingCustomerParty/a:Party',inv,ns))<>1 then
   return jsonb_build_object('status','unavailable','reason','unexpected_invoice_structure');
 end if;
 money:=(xpath(root||'/a:LegalMonetaryTotal',inv,ns))[1];
 taxes:=(xpath(root||'/a:TaxTotal[a:TaxSubtotal]',inv,ns))[1];
 breakdown:=(xpath(root||'/a:TaxTotal/a:TaxSubtotal',inv,ns))[1];
 line:=(xpath(root||'/a:InvoiceLine',inv,ns))[1];
 supplier:=(xpath(root||'/a:AccountingSupplierParty/a:Party',inv,ns))[1];
 buyer:=(xpath(root||'/a:AccountingCustomerParty/a:Party',inv,ns))[1];
 net:=public.erp_wafeq_xml_fils(xpath('/a:LegalMonetaryTotal/c:TaxExclusiveAmount/text()',money,ns)::text[]);
 gross:=public.erp_wafeq_xml_fils(xpath('/a:LegalMonetaryTotal/c:TaxInclusiveAmount/text()',money,ns)::text[]);
 payable:=public.erp_wafeq_xml_fils(xpath('/a:LegalMonetaryTotal/c:PayableAmount/text()',money,ns)::text[]);
 tax:=public.erp_wafeq_xml_fils(xpath('/a:TaxTotal/c:TaxAmount/text()',taxes,ns)::text[]);
 if net is null or gross is null or payable is null or tax is null then
   return jsonb_build_object('status','unavailable','reason','amount_fields_unavailable');
 end if;
 expected_refs:=coalesce(p_expected->'preceding_invoices','[]'::jsonb);
 if jsonb_typeof(expected_refs)<>'array' or jsonb_array_length(expected_refs)>2 then
   return jsonb_build_object('status','unavailable','reason','invalid_expected_references');
 end if;
 if cardinality(xpath(root||'/a:BillingReference',inv,ns))>2 then
   return jsonb_build_object('status','mismatch','reason','unexpected_reference_count');
 end if;
 foreach ref in array xpath(root||'/a:BillingReference/a:InvoiceDocumentReference',inv,ns) loop
   if cardinality(xpath('/a:InvoiceDocumentReference/c:ID/text()',ref,ns))<>1
      or cardinality(xpath('/a:InvoiceDocumentReference/c:IssueDate/text()',ref,ns))<>1 then
     return jsonb_build_object('status','mismatch','reason','reference_fields_missing');
   end if;
   actual_refs:=actual_refs||jsonb_build_array(jsonb_build_object(
     'invoice_number',(xpath('/a:InvoiceDocumentReference/c:ID/text()',ref,ns)::text[])[1],
     'issue_date',(xpath('/a:InvoiceDocumentReference/c:IssueDate/text()',ref,ns)::text[])[1]));
 end loop;
 checks:=jsonb_build_object(
  'identity', xpath(root||'/c:ID/text()',inv,ns)::text[]=array[p_expected->>'invoice_number'] and xpath(root||'/c:IssueDate/text()',inv,ns)::text[]=array[p_expected->>'issue_date'] and xpath(root||'/c:InvoiceTypeCode/text()',inv,ns)::text[]=array['380'],
  'currency', xpath(root||'/c:DocumentCurrencyCode/text()',inv,ns)::text[]=array['AED']
    and xpath('/a:LegalMonetaryTotal/c:TaxExclusiveAmount/@currencyID',money,ns)::text[]=array['AED']
    and xpath('/a:LegalMonetaryTotal/c:TaxInclusiveAmount/@currencyID',money,ns)::text[]=array['AED']
    and xpath('/a:LegalMonetaryTotal/c:PayableAmount/@currencyID',money,ns)::text[]=array['AED']
    and xpath('/a:TaxTotal/c:TaxAmount/@currencyID',taxes,ns)::text[]=array['AED']
    and xpath('/a:TaxSubtotal/c:TaxableAmount/@currencyID',breakdown,ns)::text[]=array['AED']
    and xpath('/a:TaxSubtotal/c:TaxAmount/@currencyID',breakdown,ns)::text[]=array['AED'],
  'amounts', net=(p_expected->>'net_fils')::bigint and tax=(p_expected->>'vat_fils')::bigint and gross=(p_expected->>'total_fils')::bigint and payable=gross and net+tax=gross
    and public.erp_wafeq_xml_fils(xpath('/a:TaxSubtotal/c:TaxableAmount/text()',breakdown,ns)::text[])=net
    and public.erp_wafeq_xml_fils(xpath('/a:TaxSubtotal/c:TaxAmount/text()',breakdown,ns)::text[])=tax,
  'vat_category', xpath('/a:TaxSubtotal/a:TaxCategory/c:ID/text()',breakdown,ns)::text[]=array['S']
    and xpath('/a:TaxSubtotal/a:TaxCategory/a:TaxScheme/c:ID/text()',breakdown,ns)::text[]=array['VAT']
    and public.erp_wafeq_xml_fils(xpath('/a:TaxSubtotal/a:TaxCategory/c:Percent/text()',breakdown,ns)::text[])=500,
  'line', public.erp_wafeq_xml_fils(xpath('/a:InvoiceLine/c:LineExtensionAmount/text()',line,ns)::text[])=net
    and xpath('/a:InvoiceLine/c:LineExtensionAmount/@currencyID',line,ns)::text[]=array['AED']
    and public.erp_wafeq_xml_fils(xpath('/a:InvoiceLine/c:InvoicedQuantity/text()',line,ns)::text[])=100
    and xpath('/a:InvoiceLine/c:InvoicedQuantity/@unitCode',line,ns)::text[]=array['E48']
    and public.erp_wafeq_xml_fils(xpath('/a:InvoiceLine/a:Price/c:PriceAmount/text()',line,ns)::text[])=net
    and xpath('/a:InvoiceLine/a:Price/c:PriceAmount/@currencyID',line,ns)::text[]=array['AED']
    and xpath('/a:InvoiceLine/a:Item/a:ClassifiedTaxCategory/c:ID/text()',line,ns)::text[]=array['S']
    and public.erp_wafeq_xml_fils(xpath('/a:InvoiceLine/a:Item/a:ClassifiedTaxCategory/c:Percent/text()',line,ns)::text[])=500,
  'seller', xpath('/a:Party/c:EndpointID/text()',supplier,ns)::text[]=array[p_expected->>'seller_tin'] and xpath('/a:Party/c:EndpointID/@schemeID',supplier,ns)::text[]=array['0235']
    and xpath('/a:Party/a:PartyTaxScheme[a:TaxScheme/c:ID="VAT"]/c:CompanyID/text()',supplier,ns)::text[]=array[p_expected->>'seller_trn'],
  'buyer', xpath('/a:Party/c:EndpointID/text()',buyer,ns)::text[]=array[p_expected->>'buyer_tin'] and xpath('/a:Party/c:EndpointID/@schemeID',buyer,ns)::text[]=array['0235']
    and xpath('/a:Party/a:PartyTaxScheme[a:TaxScheme/c:ID="VAT"]/c:CompanyID/text()',buyer,ns)::text[]=array[p_expected->>'buyer_trn'],
  'references', cardinality(xpath(root||'/a:BillingReference',inv,ns))=jsonb_array_length(expected_refs)
    and jsonb_array_length(actual_refs)=jsonb_array_length(expected_refs)
    and actual_refs @> expected_refs and expected_refs @> actual_refs,
  'no_extra_charges', cardinality(xpath(root||'/a:AllowanceCharge | '||root||'/a:InvoiceLine/a:AllowanceCharge',inv,ns))=0
    and (cardinality(xpath('/a:LegalMonetaryTotal/c:PrepaidAmount',money,ns))=0 or public.erp_wafeq_xml_fils(xpath('/a:LegalMonetaryTotal/c:PrepaidAmount/text()',money,ns)::text[])=0)
    and (cardinality(xpath('/a:LegalMonetaryTotal/c:PayableRoundingAmount',money,ns))=0 or public.erp_wafeq_xml_fils(xpath('/a:LegalMonetaryTotal/c:PayableRoundingAmount/text()',money,ns)::text[])=0)
 );
 select bool_and(value='true'::jsonb) into good from jsonb_each(checks);
 return jsonb_build_object('status',case when good then 'matched' else 'mismatch' end,'checks',checks,'net_fils',net,'vat_fils',tax,'total_fils',gross,'reference_count',jsonb_array_length(actual_refs));
exception when others then
 return jsonb_build_object('status','unavailable','reason','xml_verification_failed');
end
$fn$;
revoke all on function public.erp_verify_wafeq_contract_xml(text,jsonb) from public,anon,authenticated;
grant execute on function public.erp_verify_wafeq_contract_xml(text,jsonb) to service_role;
commit;