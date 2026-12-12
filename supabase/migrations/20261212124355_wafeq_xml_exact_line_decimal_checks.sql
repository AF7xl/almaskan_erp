begin;
-- Quantities, rates and unit prices are not document monetary amounts.
-- Accept exact decimal equivalence, never rounded values.
create function public.erp_wafeq_xml_decimal_text(p_values text[]) returns text
language sql immutable security invoker set search_path=pg_catalog
as $fn$
 select case when cardinality(p_values)=1 and p_values[1] ~ '^[0-9]{1,12}(\.[0-9]{1,18})?$' then p_values[1] else null end
$fn$;
create function public.erp_wafeq_xml_decimal_equals(p_values text[],p_expected numeric) returns boolean
language sql immutable security invoker set search_path=pg_catalog
as $fn$
 select coalesce(public.erp_wafeq_xml_decimal_text(p_values)::numeric=p_expected,false)
$fn$;
revoke all on function public.erp_wafeq_xml_decimal_text(text[]) from public,anon,authenticated;
revoke all on function public.erp_wafeq_xml_decimal_equals(text[],numeric) from public,anon,authenticated;
grant execute on function public.erp_wafeq_xml_decimal_text(text[]) to service_role;
grant execute on function public.erp_wafeq_xml_decimal_equals(text[],numeric) to service_role;
CREATE OR REPLACE FUNCTION public.erp_verify_wafeq_contract_xml(p_xml text, p_expected jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
  'line_amount', coalesce(public.erp_wafeq_xml_fils(xpath('/a:InvoiceLine/c:LineExtensionAmount/text()',line,ns)::text[])=net,false)
    and xpath('/a:InvoiceLine/c:LineExtensionAmount/@currencyID',line,ns)::text[]=array['AED'],
  'line_quantity', public.erp_wafeq_xml_decimal_equals(xpath('/a:InvoiceLine/c:InvoicedQuantity/text()',line,ns)::text[],1)
    and xpath('/a:InvoiceLine/c:InvoicedQuantity/@unitCode',line,ns)::text[]=array['E48'],
  'line_price', public.erp_wafeq_xml_decimal_equals(xpath('/a:InvoiceLine/a:Price/c:PriceAmount/text()',line,ns)::text[],net::numeric/100)
    and xpath('/a:InvoiceLine/a:Price/c:PriceAmount/@currencyID',line,ns)::text[]=array['AED'],
  'line_base_quantity', (cardinality(xpath('/a:InvoiceLine/a:Price/c:BaseQuantity',line,ns))=0
    or (public.erp_wafeq_xml_decimal_equals(xpath('/a:InvoiceLine/a:Price/c:BaseQuantity/text()',line,ns)::text[],1)
    and (cardinality(xpath('/a:InvoiceLine/a:Price/c:BaseQuantity/@unitCode',line,ns))=0 or xpath('/a:InvoiceLine/a:Price/c:BaseQuantity/@unitCode',line,ns)::text[]=array['E48']))),
  'line_vat_category', xpath('/a:InvoiceLine/a:Item/a:ClassifiedTaxCategory/c:ID/text()',line,ns)::text[]=array['S'],
  'line_vat_rate', public.erp_wafeq_xml_decimal_equals(xpath('/a:InvoiceLine/a:Item/a:ClassifiedTaxCategory/c:Percent/text()',line,ns)::text[],5),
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
 -- Explicit false for missing or malformed fields, never an unknown pass.
 select jsonb_object_agg(key,coalesce(value='true'::jsonb,false)) into checks from jsonb_each(checks);
 select bool_and(value='true'::jsonb) into good from jsonb_each(checks);
 return jsonb_build_object('status',case when good then 'matched' else 'mismatch' end,'checks',checks,'net_fils',net,'vat_fils',tax,'total_fils',gross,'reference_count',jsonb_array_length(actual_refs),
  'line_values',jsonb_build_object(
    'quantity',public.erp_wafeq_xml_decimal_text(xpath('/a:InvoiceLine/c:InvoicedQuantity/text()',line,ns)::text[]),
    'price',public.erp_wafeq_xml_decimal_text(xpath('/a:InvoiceLine/a:Price/c:PriceAmount/text()',line,ns)::text[]),
    'vat_percent',public.erp_wafeq_xml_decimal_text(xpath('/a:InvoiceLine/a:Item/a:ClassifiedTaxCategory/c:Percent/text()',line,ns)::text[]),
    'base_quantity',public.erp_wafeq_xml_decimal_text(xpath('/a:InvoiceLine/a:Price/c:BaseQuantity/text()',line,ns)::text[]),
    'unit',case when (xpath('/a:InvoiceLine/c:InvoicedQuantity/@unitCode',line,ns)::text[])[1] ~ '^[A-Z0-9]{1,3}$' then (xpath('/a:InvoiceLine/c:InvoicedQuantity/@unitCode',line,ns)::text[])[1] else null end
  ));
exception when others then
 return jsonb_build_object('status','unavailable','reason','xml_verification_failed');
end
$function$;
commit;
