begin;
CREATE FUNCTION public.erp_verify_credit_xml(p_xml text, p_expected jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
declare
 d xml;
 ns text[][]:=array[
  array['i','urn:oasis:names:specification:ubl:schema:xsd:CreditNote-2'],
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
 if cardinality(xpath('/i:CreditNote',d,ns))=1 then
   inv:=d;
 elsif cardinality(xpath('/s:StandardBusinessDocument/i:CreditNote',d,ns))=1 then
   -- XPath returns the selected element with its in-scope namespace declarations.
   inv:=(xpath('/s:StandardBusinessDocument/i:CreditNote',d,ns))[1];
 else return jsonb_build_object('status','unavailable','reason','unexpected_document_root'); end if;
 root:='/i:CreditNote';
 if cardinality(xpath(root||'/a:LegalMonetaryTotal',inv,ns))<>1
 or cardinality(xpath(root||'/a:TaxTotal[a:TaxSubtotal]',inv,ns))<>1
 or cardinality(xpath(root||'/a:TaxTotal/a:TaxSubtotal',inv,ns))<>1
 or cardinality(xpath(root||'/a:CreditNoteLine',inv,ns))<>1
 or cardinality(xpath(root||'/a:AccountingSupplierParty/a:Party',inv,ns))<>1
 or cardinality(xpath(root||'/a:AccountingCustomerParty/a:Party',inv,ns))<>1 then
   return jsonb_build_object('status','unavailable','reason','unexpected_invoice_structure');
 end if;
 money:=(xpath(root||'/a:LegalMonetaryTotal',inv,ns))[1];
 taxes:=(xpath(root||'/a:TaxTotal[a:TaxSubtotal]',inv,ns))[1];
 breakdown:=(xpath(root||'/a:TaxTotal/a:TaxSubtotal',inv,ns))[1];
 line:=(xpath(root||'/a:CreditNoteLine',inv,ns))[1];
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
  'identity', xpath(root||'/c:ID/text()',inv,ns)::text[]=array[p_expected->>'invoice_number'] and xpath(root||'/c:IssueDate/text()',inv,ns)::text[]=array[p_expected->>'issue_date'] and xpath(root||'/c:CreditNoteTypeCode/text()',inv,ns)::text[]=array['381'],
  'reason', xpath(root||'/a:DiscrepancyResponse/c:ResponseCode/text()',inv,ns)::text[]=array[p_expected->>'reason_code'],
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
  'line_amount', coalesce(public.erp_wafeq_xml_fils(xpath('/a:CreditNoteLine/c:LineExtensionAmount/text()',line,ns)::text[])=net,false)
    and xpath('/a:CreditNoteLine/c:LineExtensionAmount/@currencyID',line,ns)::text[]=array['AED'],
  'line_quantity', public.erp_wafeq_xml_decimal_equals(xpath('/a:CreditNoteLine/c:CreditedQuantity/text()',line,ns)::text[],1)
    and xpath('/a:CreditNoteLine/c:CreditedQuantity/@unitCode',line,ns)::text[]=array['E48'],
  'line_price', public.erp_wafeq_xml_decimal_equals(xpath('/a:CreditNoteLine/a:Price/c:PriceAmount/text()',line,ns)::text[],net::numeric/100)
    and xpath('/a:CreditNoteLine/a:Price/c:PriceAmount/@currencyID',line,ns)::text[]=array['AED'],
  'line_base_quantity', (cardinality(xpath('/a:CreditNoteLine/a:Price/c:BaseQuantity',line,ns))=0
    or (public.erp_wafeq_xml_decimal_equals(xpath('/a:CreditNoteLine/a:Price/c:BaseQuantity/text()',line,ns)::text[],1)
    and (cardinality(xpath('/a:CreditNoteLine/a:Price/c:BaseQuantity/@unitCode',line,ns))=0 or xpath('/a:CreditNoteLine/a:Price/c:BaseQuantity/@unitCode',line,ns)::text[]=array['E48']))),
  'line_vat_category', xpath('/a:CreditNoteLine/a:Item/a:ClassifiedTaxCategory/c:ID/text()',line,ns)::text[]=array['S'],
  'line_vat_rate', public.erp_wafeq_xml_decimal_equals(xpath('/a:CreditNoteLine/a:Item/a:ClassifiedTaxCategory/c:Percent/text()',line,ns)::text[],5),
  'seller', xpath('/a:Party/c:EndpointID/text()',supplier,ns)::text[]=array[p_expected->>'seller_tin'] and xpath('/a:Party/c:EndpointID/@schemeID',supplier,ns)::text[]=array['0235']
    and xpath('/a:Party/a:PartyTaxScheme[a:TaxScheme/c:ID="VAT"]/c:CompanyID/text()',supplier,ns)::text[]=array[p_expected->>'seller_trn'],
  'buyer', xpath('/a:Party/c:EndpointID/text()',buyer,ns)::text[]=array[p_expected->>'buyer_tin'] and xpath('/a:Party/c:EndpointID/@schemeID',buyer,ns)::text[]=array['0235']
    and xpath('/a:Party/a:PartyTaxScheme[a:TaxScheme/c:ID="VAT"]/c:CompanyID/text()',buyer,ns)::text[]=array[p_expected->>'buyer_trn'],
  'party_names', xpath('/a:Party/a:PartyLegalEntity/c:RegistrationName/text()',supplier,ns)::text[]=array[p_expected->>'seller_name']
    and xpath('/a:Party/a:PartyLegalEntity/c:RegistrationName/text()',buyer,ns)::text[]=array[p_expected->>'buyer_name'],
  'references', cardinality(xpath(root||'/a:BillingReference',inv,ns))=jsonb_array_length(expected_refs)
    and jsonb_array_length(actual_refs)=jsonb_array_length(expected_refs)
    and actual_refs @> expected_refs and expected_refs @> actual_refs,
  'no_extra_charges', cardinality(xpath(root||'/a:AllowanceCharge | '||root||'/a:CreditNoteLine/a:AllowanceCharge',inv,ns))=0
    and (cardinality(xpath('/a:LegalMonetaryTotal/c:PrepaidAmount',money,ns))=0 or public.erp_wafeq_xml_fils(xpath('/a:LegalMonetaryTotal/c:PrepaidAmount/text()',money,ns)::text[])=0)
    and (cardinality(xpath('/a:LegalMonetaryTotal/c:PayableRoundingAmount',money,ns))=0 or public.erp_wafeq_xml_fils(xpath('/a:LegalMonetaryTotal/c:PayableRoundingAmount/text()',money,ns)::text[])=0)
 );
 -- Explicit false for missing or malformed fields, never an unknown pass.
 select jsonb_object_agg(key,coalesce(value='true'::jsonb,false)) into checks from jsonb_each(checks);
 select bool_and(value='true'::jsonb) into good from jsonb_each(checks);
 return jsonb_build_object('status',case when good then 'matched' else 'mismatch' end,'checks',checks,'net_fils',net,'vat_fils',tax,'total_fils',gross,'reference_count',jsonb_array_length(actual_refs),
  'line_values',jsonb_build_object(
    'quantity',public.erp_wafeq_xml_decimal_text(xpath('/a:CreditNoteLine/c:CreditedQuantity/text()',line,ns)::text[]),
    'price',public.erp_wafeq_xml_decimal_text(xpath('/a:CreditNoteLine/a:Price/c:PriceAmount/text()',line,ns)::text[]),
    'vat_percent',public.erp_wafeq_xml_decimal_text(xpath('/a:CreditNoteLine/a:Item/a:ClassifiedTaxCategory/c:Percent/text()',line,ns)::text[]),
    'base_quantity',public.erp_wafeq_xml_decimal_text(xpath('/a:CreditNoteLine/a:Price/c:BaseQuantity/text()',line,ns)::text[]),
    'unit',case when (xpath('/a:CreditNoteLine/c:CreditedQuantity/@unitCode',line,ns)::text[])[1] ~ '^[A-Z0-9]{1,3}$' then (xpath('/a:CreditNoteLine/c:CreditedQuantity/@unitCode',line,ns)::text[])[1] else null end
  ));
exception when others then
 return jsonb_build_object('status','unavailable','reason','xml_verification_failed');
end
$function$;

revoke all on function public.erp_verify_credit_xml(text,jsonb) from public,anon,authenticated,service_role;
create table public.erp_einvoice_credit_xml_evidence(
 observation_id uuid primary key references public.erp_einvoice_credit_observations(id),
 draft_id uuid not null references public.erp_einvoice_credit_issuances(draft_id),
 company_id integer not null references public.erp_company(id),
 document_id text not null,
 xml_sha256 text not null check(xml_sha256 ~ '^[0-9a-f]{64}$'),
 xml_text text not null check(octet_length(xml_text) between 1 and 262144),
 verification jsonb not null check(verification->>'status'='matched'),
 verified_at timestamptz not null default clock_timestamp(),
 check(xml_sha256=encode(sha256(convert_to(xml_text,'UTF8')),'hex'))
);
alter table public.erp_einvoice_credit_xml_evidence enable row level security;
revoke all on public.erp_einvoice_credit_xml_evidence from public,anon,authenticated,service_role;
grant select(observation_id,draft_id,company_id,document_id,xml_sha256,verified_at) on public.erp_einvoice_credit_xml_evidence to service_role;
create trigger credit_xml_evidence_immutable before update or delete on public.erp_einvoice_credit_xml_evidence for each row execute function public.erp_live_evidence_immutable();
create function public.erp_record_credit_xml(p_company integer,p_draft uuid,p_xml text,p_sha text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare q public.erp_einvoice_credit_issuances%rowtype; d public.erp_einvoice_credit_drafts%rowtype; o public.erp_einvoice_credit_observations%rowtype; e jsonb; expected jsonb; result jsonb; existing text;
begin
 if not public.erp_live_credit_issue_enabled() or not public.erp_live_submission_release_enabled() then raise exception 'Credit release locked' using errcode='42501';end if;
 if p_xml is null or octet_length(p_xml) not between 1 and 262144 or p_sha is distinct from encode(sha256(convert_to(p_xml,'UTF8')),'hex') then return jsonb_build_object('status','unavailable','reason','xml_hash_mismatch');end if;
 select * into d from public.erp_einvoice_credit_drafts where id=p_draft and company_id=p_company;
 if not found then return jsonb_build_object('status','unavailable');end if;
 perform 1 from public.erp_einvoice_live_submissions where id=d.original_submission_id and company_id=p_company for update;
 select * into q from public.erp_einvoice_credit_issuances where draft_id=p_draft and company_id=p_company for update;
 if not found or q.status<>'accepted' or not exists(select 1 from public.erp_wafeq_live_connections l where l.company_id=p_company and l.attempt_id=q.connection_attempt_id and l.taxpayer_id=q.taxpayer_id and l.grant_id=q.grant_id and l.status='authorized' and l.requested_mode='outgoing' and l.approved_scopes=array['invoices:read','invoices:write','taxpayer:read']) then return jsonb_build_object('status','unavailable');end if;
 select * into o from public.erp_einvoice_credit_observations where draft_id=p_draft and document_id=q.document_id order by observed_at desc,id desc limit 1;
 if not found or o.delivery_status<>'delivered_confirmed' or o.reporting_status<>'reported' then return jsonb_build_object('status','unavailable');end if;
 select a.evidence into strict e from public.erp_einvoice_live_submissions s join public.erp_einvoice_local_drafts a on a.id=s.draft_id and a.company_id=s.company_id and a.content_sha256=d.original_evidence_sha256 where s.id=d.original_submission_id and s.company_id=p_company;
 if coalesce(e#>>'{seller_snapshot,trn}','') !~ '^1[0-9]{12}03$' or coalesce(e#>>'{buyer_snapshot,trn}','') !~ '^1[0-9]{12}03$' or nullif(btrim(e#>>'{seller_snapshot,name}'),'') is null or nullif(btrim(e#>>'{buyer_snapshot,name}'),'') is null or nullif(btrim(e#>>'{seller_snapshot,address}'),'') is null or nullif(btrim(e#>>'{buyer_snapshot,address}'),'') is null then return jsonb_build_object('status','unavailable','reason','party_archive_incomplete');end if;
 expected:=jsonb_build_object('invoice_number',q.credit_note_number,'issue_date',q.issue_date::text,'net_fils',d.net_fils,'vat_fils',d.vat_fils,'total_fils',d.total_fils,
 'seller_name',e#>>'{seller_snapshot,name}','seller_trn',e#>>'{seller_snapshot,trn}','seller_tin',left(e#>>'{seller_snapshot,trn}',10),
 'buyer_name',e#>>'{buyer_snapshot,name}','buyer_trn',e#>>'{buyer_snapshot,trn}','buyer_tin',left(e#>>'{buyer_snapshot,trn}',10),
 'reason_code',q.payload::jsonb->>'credit_note_reason_code','preceding_invoices',jsonb_build_array(jsonb_build_object('invoice_number',d.original_invoice_number,'issue_date',d.original_issue_date::text)));
 result:=public.erp_verify_credit_xml(p_xml,expected);
 if result->>'status' is distinct from 'matched' then return result;end if;
 select xml_sha256 into existing from public.erp_einvoice_credit_xml_evidence where observation_id=o.id;
 if found then
  if existing<>p_sha then return jsonb_build_object('status','mismatch','reason','xml_changed_for_observation');end if;
  return result;
 end if;
 -- Once a provider artifact is archived, a different byte sequence requires
 -- controlled review; never silently replace an earlier fiscal artifact.
 if exists(select 1 from public.erp_einvoice_credit_xml_evidence x where x.draft_id=d.id and x.xml_sha256<>p_sha) then return jsonb_build_object('status','mismatch','reason','archived_xml_changed');end if;
 insert into public.erp_einvoice_credit_xml_evidence(observation_id,draft_id,company_id,document_id,xml_sha256,xml_text,verification) values(o.id,d.id,p_company,q.document_id,p_sha,p_xml,result);
 return result;
end $$;
revoke all on function public.erp_record_credit_xml(integer,uuid,text,text) from public,anon,authenticated,service_role;
create function public.erp_credit_posting_requires_xml() returns trigger language plpgsql security invoker set search_path=pg_catalog as $$
begin
 if not exists(select 1 from public.erp_einvoice_credit_xml_evidence x where x.observation_id=new.observation_id and x.draft_id=new.draft_id and x.company_id=new.company_id and x.document_id=new.document_id) then raise exception 'Reconciled reported credit XML required' using errcode='22023';end if;
 return new;
end $$;
revoke all on function public.erp_credit_posting_requires_xml() from public,anon,authenticated,service_role;
create trigger credit_posting_requires_xml before insert on public.erp_einvoice_credit_postings for each row execute function public.erp_credit_posting_requires_xml();
-- Existing lease fences the observation and XML in the same transaction.
create function public.erp_finish_credit_check_xml(p_company integer,p_draft uuid,p_lease uuid,p_receipt_http integer,p_receipt jsonb,p_doc_http integer,p_doc jsonb,p_retry_after integer,p_xml text,p_sha text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare result jsonb; verified jsonb;
begin
 result:=public.erp_finish_credit_check(p_company,p_draft,p_lease,p_receipt_http,p_receipt,p_doc_http,p_doc,p_retry_after);
 if result->>'status'='observed' and result->>'delivery_status'='delivered_confirmed' and result->>'reporting_status'='reported' then
   verified:=public.erp_record_credit_xml(p_company,p_draft,p_xml,p_sha);
   if verified->>'status' is distinct from 'matched' then
     update public.erp_einvoice_credit_check_jobs set next_check_at=clock_timestamp()+interval '5 minutes' where draft_id=p_draft;
     return result||jsonb_build_object('xml_status',coalesce(verified->>'status','unavailable'),'delay_seconds',300);
   end if;
   return result||jsonb_build_object('xml_status','matched');
 end if;
 return result;
end $$;
revoke all on function public.erp_finish_credit_check_xml(integer,uuid,uuid,integer,jsonb,integer,jsonb,integer,text,text) from public,anon,authenticated,service_role;
commit;