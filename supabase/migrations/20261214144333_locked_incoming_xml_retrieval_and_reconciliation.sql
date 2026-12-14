begin;
-- Private read authorization for the bounded retrieval service.
create function public.erp_incoming_load_grant(p_company integer,p_user uuid) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare g public.erp_incoming_grants%rowtype; trn text;
begin
 if not public.erp_incoming_release_enabled() then return null;end if;
 if not exists(select 1 from public.erp_company_access a join public.erp_members m on m.user_id=a.user_id where a.company_id=p_company and a.user_id=p_user and m.active and m.role='admin') then return null;end if;
 select * into g from public.erp_incoming_grants where company_id=p_company and revoked_at is null;
 if not found then return null;end if;
 select c.trn into trn from public.erp_company c where c.id=p_company;
 if coalesce(trn,'') !~ '^1[0-9]{12}03$' or left(trn,10)<>g.tin then return null;end if;
 return jsonb_build_object('company_id',g.company_id,'attempt_id',g.attempt_id,'taxpayer_id',g.taxpayer_id,'grant_id',g.grant_id,'tin',g.tin,'buyer_trn',trn,'scopes',g.scopes);
end $$;
revoke all on function public.erp_incoming_load_grant(integer,uuid) from public,anon,authenticated,service_role;
-- Narrow standard-rate invoice XML extraction. No external entity parsing,
-- no floating-point money, no rounding adjustments or implicit tax recovery.
create function public.erp_incoming_parse_xml(p_xml text,p_meta jsonb,p_buyer text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare d xml; inv xml; ln xml; ns text[][]:=array[array['i','urn:oasis:names:specification:ubl:schema:xsd:Invoice-2'],array['c','urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2'],array['a','urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2'],array['s','http://www.unece.org/cefact/namespaces/StandardBusinessDocumentHeader']];
 root text:='/i:Invoice'; vals text[]; num text; issue text; due text; seller text; seller_name text; buyer text; net bigint; vat bigint; gross bigint; line_net bigint; sum_net bigint:=0; qty numeric; price numeric; base_qty numeric; ls jsonb:='[]'::jsonb; line_name text; line_count integer; meta_total bigint;
begin
 if p_xml is null or octet_length(p_xml) not between 1 and 262144 or p_xml ~* '<![[:space:]]*(DOCTYPE|ENTITY)' or not xml_is_well_formed_document(p_xml) then return null;end if;
 if p_meta->>'status' is distinct from 'received' or p_meta->>'invoice_type_code' is distinct from '380' or p_meta->>'currency' is distinct from 'AED' or coalesce(p_meta->>'document_id','') !~ '^inv_[A-Za-z0-9_-]{1,100}$' or coalesce(p_buyer,'') !~ '^1[0-9]{12}03$' then return null;end if;
 meta_total:=public.erp_wafeq_xml_fils(array[p_meta->>'total']);
 d:=xmlparse(document p_xml);
 if cardinality(xpath(root,d,ns))=1 then inv:=d;
 elsif cardinality(xpath('/s:StandardBusinessDocument/i:Invoice',d,ns))=1 then inv:=(xpath('/s:StandardBusinessDocument/i:Invoice',d,ns))[1];else return null;end if;
 if xpath(root||'/c:InvoiceTypeCode/text()',inv,ns)::text[] is distinct from array['380'] or xpath(root||'/c:DocumentCurrencyCode/text()',inv,ns)::text[] is distinct from array['AED']
 or cardinality(xpath(root||'/a:AllowanceCharge | '||root||'/a:InvoiceLine/a:AllowanceCharge | '||root||'/a:InvoiceLine/a:Price/a:AllowanceCharge | '||root||'/a:BillingReference',inv,ns))<>0
 or cardinality(xpath(root||'/a:LegalMonetaryTotal',inv,ns))<>1 or cardinality(xpath(root||'/a:TaxTotal',inv,ns))<>1 or cardinality(xpath(root||'/a:TaxTotal/a:TaxSubtotal',inv,ns))<>1
 or cardinality(xpath(root||'/a:AccountingSupplierParty/a:Party',inv,ns))<>1 or cardinality(xpath(root||'/a:AccountingCustomerParty/a:Party',inv,ns))<>1 then return null;end if;
 vals:=xpath(root||'/c:ID/text()',inv,ns)::text[];if cardinality(vals)<>1 then return null;end if;num:=vals[1];
 vals:=xpath(root||'/c:IssueDate/text()',inv,ns)::text[];if cardinality(vals)<>1 then return null;end if;issue:=vals[1];
 vals:=xpath(root||'/c:DueDate/text()',inv,ns)::text[];if cardinality(vals)>1 then return null;end if;due:=vals[1];
 vals:=xpath(root||'/a:AccountingSupplierParty/a:Party/a:PartyTaxScheme[a:TaxScheme/c:ID="VAT"]/c:CompanyID/text()',inv,ns)::text[];if cardinality(vals)<>1 then return null;end if;seller:=vals[1];
 vals:=xpath(root||'/a:AccountingCustomerParty/a:Party/a:PartyTaxScheme[a:TaxScheme/c:ID="VAT"]/c:CompanyID/text()',inv,ns)::text[];if cardinality(vals)<>1 then return null;end if;buyer:=vals[1];
 select x.name into strict seller_name from xmltable(xmlnamespaces('urn:oasis:names:specification:ubl:schema:xsd:Invoice-2' as i,'urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2' as a,'urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2' as c),'/i:Invoice/a:AccountingSupplierParty/a:Party/a:PartyLegalEntity/c:RegistrationName' passing inv columns name text path '.') x;
 if num is distinct from p_meta->>'invoice_number' or buyer is distinct from p_buyer or seller=buyer or coalesce(seller,'') !~ '^1[0-9]{12}03$' or coalesce(length(btrim(seller_name)),0) not between 1 and 250
 or p_meta->>'seller_id' is distinct from '0235:'||left(seller,10) or p_meta->>'buyer_id' is distinct from '0235:'||left(buyer,10)
 or xpath(root||'/a:AccountingSupplierParty/a:Party/c:EndpointID/text()',inv,ns)::text[] is distinct from array[left(seller,10)]
 or xpath(root||'/a:AccountingCustomerParty/a:Party/c:EndpointID/text()',inv,ns)::text[] is distinct from array[left(buyer,10)]
 or xpath(root||'/a:AccountingSupplierParty/a:Party/c:EndpointID/@schemeID',inv,ns)::text[] is distinct from array['0235']
 or xpath(root||'/a:AccountingCustomerParty/a:Party/c:EndpointID/@schemeID',inv,ns)::text[] is distinct from array['0235'] then return null;end if;
 net:=public.erp_wafeq_xml_fils(xpath(root||'/a:LegalMonetaryTotal/c:TaxExclusiveAmount/text()',inv,ns)::text[]);
 vat:=public.erp_wafeq_xml_fils(xpath(root||'/a:TaxTotal/c:TaxAmount/text()',inv,ns)::text[]);
 gross:=public.erp_wafeq_xml_fils(xpath(root||'/a:LegalMonetaryTotal/c:TaxInclusiveAmount/text()',inv,ns)::text[]);
 if net is null or net<=0 or vat is null or gross is null or vat<>round(net::numeric*0.05) or gross<>net+vat or gross is distinct from meta_total
 or public.erp_wafeq_xml_fils(xpath(root||'/a:LegalMonetaryTotal/c:PayableAmount/text()',inv,ns)::text[]) is distinct from gross
 or public.erp_wafeq_xml_fils(xpath(root||'/a:TaxTotal/a:TaxSubtotal/c:TaxableAmount/text()',inv,ns)::text[]) is distinct from net
 or public.erp_wafeq_xml_fils(xpath(root||'/a:TaxTotal/a:TaxSubtotal/c:TaxAmount/text()',inv,ns)::text[]) is distinct from vat
 or xpath(root||'/a:TaxTotal/a:TaxSubtotal/a:TaxCategory/c:ID/text()',inv,ns)::text[] is distinct from array['S']
 or not public.erp_wafeq_xml_decimal_equals(xpath(root||'/a:TaxTotal/a:TaxSubtotal/a:TaxCategory/c:Percent/text()',inv,ns)::text[],5)
 or xpath(root||'/a:TaxTotal/a:TaxSubtotal/a:TaxCategory/a:TaxScheme/c:ID/text()',inv,ns)::text[] is distinct from array['VAT']
 or cardinality(xpath(root||'/a:LegalMonetaryTotal/c:PrepaidAmount | '||root||'/a:LegalMonetaryTotal/c:PayableRoundingAmount | '||root||'/a:LegalMonetaryTotal/c:AllowanceTotalAmount | '||root||'/a:LegalMonetaryTotal/c:ChargeTotalAmount',inv,ns))<>0 then return null;end if;
 -- All document money currencies must be AED, including each line/price.
 if cardinality(xpath(root||'//c:TaxAmount[not(@currencyID="AED")] | '||root||'//c:TaxableAmount[not(@currencyID="AED")] | '||root||'//c:TaxExclusiveAmount[not(@currencyID="AED")] | '||root||'//c:TaxInclusiveAmount[not(@currencyID="AED")] | '||root||'//c:PayableAmount[not(@currencyID="AED")] | '||root||'//c:LineExtensionAmount[not(@currencyID="AED")] | '||root||'//c:PriceAmount[not(@currencyID="AED")]',inv,ns))<>0 then return null;end if;
 line_count:=cardinality(xpath(root||'/a:InvoiceLine',inv,ns));if line_count not between 1 and 100 then return null;end if;
 foreach ln in array xpath(root||'/a:InvoiceLine',inv,ns) loop
  line_net:=public.erp_wafeq_xml_fils(xpath('/a:InvoiceLine/c:LineExtensionAmount/text()',ln,ns)::text[]);
  qty:=public.erp_wafeq_xml_decimal_text(xpath('/a:InvoiceLine/c:InvoicedQuantity/text()',ln,ns)::text[])::numeric;
  price:=public.erp_wafeq_xml_decimal_text(xpath('/a:InvoiceLine/a:Price/c:PriceAmount/text()',ln,ns)::text[])::numeric;
  base_qty:=case when cardinality(xpath('/a:InvoiceLine/a:Price/c:BaseQuantity',ln,ns))=0 then 1 else public.erp_wafeq_xml_decimal_text(xpath('/a:InvoiceLine/a:Price/c:BaseQuantity/text()',ln,ns)::text[])::numeric end;
  if line_net is null or line_net<=0 or qty is null or qty<=0 or price is null or price<=0 or base_qty is null or base_qty<=0 or line_net<>round(qty*price/base_qty*100)
  or xpath('/a:InvoiceLine/a:Item/a:ClassifiedTaxCategory/c:ID/text()',ln,ns)::text[] is distinct from array['S'] or not public.erp_wafeq_xml_decimal_equals(xpath('/a:InvoiceLine/a:Item/a:ClassifiedTaxCategory/c:Percent/text()',ln,ns)::text[],5) then return null;end if;
  vals:=xpath('/a:InvoiceLine/a:Item/c:Name/text()',ln,ns)::text[];if cardinality(vals)<>1 or coalesce(length(btrim(vals[1])),0) not between 1 and 800 then return null;end if;line_name:=vals[1];
  sum_net:=sum_net+line_net;ls:=ls||jsonb_build_array(jsonb_build_object('name',line_name,'quantity',qty,'price',price,'base_quantity',base_qty,'net_fils',line_net));
 end loop;
 if sum_net<>net then return null;end if;
 return jsonb_build_object('provider_document_id',p_meta->>'document_id','direction','inbound','currency','AED','invoice_type_code','380','buyer_trn',buyer,'supplier_trn',seller,'supplier_name',seller_name,'invoice_number',num,'issue_date',issue,'due_date',due,'net_fils',net,'vat_fils',vat,'total_fils',gross,'lines',ls,'xml_sha256',encode(sha256(convert_to(p_xml,'UTF8')),'hex'),'xml_text',p_xml);
exception when others then return null;
end $$;
revoke all on function public.erp_incoming_parse_xml(text,jsonb,text) from public,anon,authenticated,service_role;
create function public.erp_incoming_ingest_xml(p_company integer,p_user uuid,p_attempt uuid,p_meta jsonb,p_xml text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare g jsonb;e jsonb;
begin
 g:=public.erp_incoming_load_grant(p_company,p_user);
 if g is null or g->>'attempt_id' is distinct from p_attempt::text then raise exception 'Incoming authorization required' using errcode='42501';end if;
 e:=public.erp_incoming_parse_xml(p_xml,p_meta,g->>'buyer_trn');
 if e is null then return jsonb_build_object('status','unsupported_or_unverified','financial_posted',false);end if;
 return public.erp_incoming_ingest(p_company,p_user,p_attempt,e);
end $$;
revoke all on function public.erp_incoming_ingest_xml(integer,uuid,uuid,jsonb,text) from public,anon,authenticated,service_role;
commit;