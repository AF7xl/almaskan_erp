import {mapPercentageFinancials} from "./percentage_mapper.mjs";
import {readContractTotal} from "./contract_reconciliation.mjs";
import {readSubmissionReceipt,matchRecoveredDocument} from "./submission_recovery.mjs";
import {sandboxRoute,checkValidation,inspectDocument,findOutbound,strictDocument,sanitizedXmlEvidence} from "./customer_sandbox_evidence.mjs";

const TABLE="erp_wafeq_sandbox_documents";
const day=ms=>new Date(ms+14400000).toISOString().slice(0,10);
const uuid=v=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
// Only copy reconciled amount, tax rate and issue date. Never transmit customer
// names, TRNs, addresses, project references, invoice numbers or descriptions.
export function buildSandboxCopy(source,connection,id,scenario="delivery"){
  if(!uuid(id)||!uuid(source?.id)||source?.company_id!==connection?.company_id||
     !Number.isInteger(source.version)||source.version<0||
     typeof source.invoice_number!=="string"||!source.invoice_number.trim()||source.invoice_number.length>250||
     !/^1\d{9}$/.test(connection.tin??"")||!Number.isFinite(Date.parse(source.issued_at)))return null;
  const f=mapPercentageFinancials(source);
  if(!f.ok)return null;
  const route=sandboxRoute(scenario,connection.tin);
  if(!route)return null;
  const buyerTin=route.buyer;
  const issue=Date.parse(source.issued_at),number="SBX-"+id;
  const payload={invoice_number:number,source_id:id,issue_date:day(issue),due_date:day(issue+30*86400000),currency:"AED",
    customer:{id:"0235:"+buyerTin,name:"InfitBooks Sandbox Buyer",vat_number:buyerTin+"00003",
      legal_registration:{type:"TL",id:"TEST-10001",authority:"Dubai Economy and Tourism"},
      address:{street:"Test Street 1",city:"Dubai",country:"AE",country_subentity:"DXB"}},
    line_items:[{...f.line,description:f.rawPercent+"% Sandbox construction service"}]};
  return {id,company_id:connection.company_id,connection_attempt_id:connection.attempt_id,taxpayer_id:connection.taxpayer_id,
    grant_id:connection.grant_id,source_invoice_id:source.id,source_version:source.version,source_invoice_number:source.invoice_number,scenario,document_kind:"invoice",parent_sandbox_id:null,source_kind:"erp_invoice",
    invoice_number:number,idempotency_key:number,payload:JSON.stringify(payload),net_fils:f.net,vat_fils:f.tax,total_fils:f.total};
}
export function buildStandalonePractice(row,id,issueDate,scenario){
  if(!/^\d{4}-\d{2}-\d{2}$/.test(issueDate)||!Number.isFinite(Date.parse(issueDate))||new Date(issueDate).toISOString().slice(0,10)!==issueDate)return null;
  const fictional={id,company_id:row.company_id,version:0,status:"issued",kind:"tax_invoice",billing_mode:"tax_percent",invoice_number:"Fictional practice invoice",subject:"Fictional practice service",issued_at:issueDate+"T00:00:00+04:00",installment_percent:100,taxable_base_fils:100000,net_fils:100000,vat_fils:5000,total_fils:105000,lines:[{description:"Fictional practice service",charge_fils:100000,line_vat_fils:5000}]};
  const copy=buildSandboxCopy(fictional,row,id,scenario);
  return copy?{...copy,source_kind:"practice"}:null;
}
// One full reversal of a verified fictional invoice. This does not read/write
// ERP credit records, allocate a fiscal credit number or change accounting.
export function buildSandboxCredit(original,row,id,issueDate){
  if(!uuid(id)||!uuid(original?.id)||id===original.id||original.company_id!==row.company_id||original.connection_attempt_id!==row.attempt_id||original.grant_id!==row.grant_id||original.taxpayer_id!==row.taxpayer_id||original.document_kind!=="invoice"||original.scenario!=="delivery"||original.status!=="accepted"||original.xml_status!=="matched"||original.tracking_state!=="verified"||original.amount_status!=="total_matched"||!["forwarded","delivered_confirmed"].includes(original.delivery_status)||!/^inv_[A-Za-z0-9_-]{1,100}$/.test(original.document_id??""))return null;
  if(![original.net_fils,original.vat_fils,original.total_fils].every(Number.isSafeInteger)||original.net_fils<=0||original.net_fils+original.vat_fils!==original.total_fils||Number((BigInt(original.net_fils)*5n+50n)/100n)!==original.vat_fils)return null;
  let p;try{p=JSON.parse(original.payload);}catch{return null;}
  const route=sandboxRoute("delivery",row.tin);
  if(!route||p.customer?.id!=="0235:"+route.buyer||p.customer?.vat_number!==route.buyer+"00003"||p.invoice_number!==original.invoice_number||p.source_id!==original.id||p.currency!=="AED"||!/^\d{4}-\d{2}-\d{2}$/.test(issueDate)||!Number.isFinite(Date.parse(issueDate))||new Date(issueDate).toISOString().slice(0,10)!==issueDate||issueDate<p.issue_date)return null;
  const number="SBX-"+id;
  const body={credit_note_number:number,source_id:id,issue_date:issueDate,currency:"AED",previous_invoice_source:"ap",previous_document_id:original.document_id,credit_note_reason_code:"DL8.61.1.A",customer:p.customer,line_items:[{description:"Sandbox full cancellation practice",quantity:1,unit_code:"E48",unit_price:original.net_fils/100,tax_category:"S",tax_percent:5}]};
  return {id,company_id:row.company_id,connection_attempt_id:row.attempt_id,taxpayer_id:row.taxpayer_id,grant_id:row.grant_id,source_invoice_id:original.source_invoice_id,source_version:original.source_version,source_invoice_number:original.source_invoice_number,source_kind:original.source_kind,scenario:"delivery",document_kind:"credit_note",parent_sandbox_id:original.id,invoice_number:number,idempotency_key:number,payload:JSON.stringify(body),net_fils:original.net_fils,vat_fils:original.vat_fils,total_fils:original.total_fils};
}


// All credentials, wire formats and provider-specific identifiers stay here.
// A provider instance is created by the Edge Function, never from a request field.
export function createWafeqSandboxProvider({getKey,parseTracking,verifyXml=async()=>null,fetcher=fetch}){
  const key=getKey();
  return {
    id:"wafeq",environment:"sandbox",table:TABLE,
    configured:/^pk_test_[A-Za-z0-9_-]+$/.test(key??""),
    authorized:r=>/^txpay_[A-Za-z0-9_-]+$/.test(r.taxpayer_id??"")&&/^tgr_[A-Za-z0-9_-]+$/.test(r.grant_id??"")&&
      /^1\d{9}$/.test(r.tin??"")&&Array.isArray(r.approved_scopes)&&r.approved_scopes.includes("invoices:read")&&r.approved_scopes.includes("invoices:write"),
    issueDate:saved=>JSON.parse(saved.payload).issue_date,
    validReference:id=>/^inv_[A-Za-z0-9_-]{1,100}$/.test(id??""),
    buildSandboxCopy,buildStandalonePractice,buildSandboxCredit,sandboxRoute,
    bind(row,stillAllowed){
      if(!this.configured||!this.authorized(row))throw Error("sandbox_connection_required");
      const headers={Authorization:"Api-Key "+key,"x-ae-taxpayer-id":row.taxpayer_id,"x-ae-grant-id":row.grant_id,Accept:"application/json","Content-Type":"application/json"};
      const provider=async(path,method,body,extra={})=>{
        if(!await stillAllowed())throw Error("authorization_changed");
        const r=await fetcher("https://api.wafeq.com/ae/v1/"+path,{method,redirect:"error",signal:AbortSignal.timeout(18000),headers:{...headers,...extra},...(body===undefined?{}:{body})});
        if(![200,202].includes(r.status)){await r.body?.cancel();return {http:r.status,data:null};}
        if(!r.body)return {http:r.status,data:null};
        const reader=r.body.getReader(),chunks=[];let bytes=0;
        try{while(true){const {done,value}=await reader.read();if(done)break;bytes+=value.length;if(bytes>524288){await reader.cancel();throw Error("response_too_large");}chunks.push(value);}}
        finally{reader.releaseLock();}
        const out=new Uint8Array(bytes);let offset=0;for(const c of chunks){out.set(c,offset);offset+=c.length;}
        return {http:r.status,data:JSON.parse(new TextDecoder().decode(out))};
      };
      const originalUncredited=async(original)=>{
        if(!original||!/^inv_[A-Za-z0-9_-]{1,100}$/.test(original.document_id??""))return false;
        try{
          const r=await provider("invoices/"+encodeURIComponent(original.document_id),"GET");
          const d=r.http===200?strictDocument(r.data,original):null;
          return !!d&&["forwarded","delivered_confirmed"].includes(d.delivery_status)&&["not_reported","reported"].includes(d.tdd_status)&&!d.credited_by_invoice_number&&readContractTotal(d,{...original,source_id:original.id}).status==="total_matched";
        }catch{return false;}
      };

      const endpoint=s=>s.document_kind==="credit_note"?"credit-notes":"invoices";
      const receiptFor=(r,s)=>{
        const receipt=readSubmissionReceipt(r.http,r.data);
        return receipt&&(r.data.invoice_id==null||r.data.invoice_id===s.invoice_number)?receipt:null;
      };
      return {
        originalUncredited,
        async validate(saved,route){
          const result=await provider(endpoint(saved)+"/validate","POST",saved.payload);
          return checkValidation(result.data,result.http,saved,JSON.parse(saved.payload),route);
        },
        async submit(saved){
          const result=await provider(endpoint(saved),"POST",saved.payload,{"Idempotency-Key":saved.idempotency_key,Prefer:"respond-async"});
          return receiptFor(result,saved);
        },
        async recover(saved){
          const receipt=receiptFor(await provider("submissions/receipt","GET",undefined,{"Idempotency-Key":saved.idempotency_key}),saved);
          if(!receipt)return null;
          const detail=await provider("invoices/"+encodeURIComponent(receipt.document_id),"GET");
          const matched=detail.http===200?strictDocument(detail.data,{...saved,document_id:receipt.document_id}):null;
          return matched&&matchRecoveredDocument(matched,{...saved,source_id:saved.id},receipt.document_id)?receipt:null;
        },
        async track(saved){
          const credit=saved.document_kind==="credit_note",identity={...saved,source_id:saved.id};
          const unavailable=reason=>({failure:reason});
          const httpReason=http=>http===401||http===403?"permission":http===429?"rate_limit":http===404?"not_found":"provider_error";
          let lookup;
          try{
            const r=await provider("invoices/"+encodeURIComponent(saved.document_id),"GET");
            lookup=r.http===200?inspectDocument(r.data,saved):{reason:httpReason(r.http)};
            // Bounded, read-only fallback only for absent/incomplete detail. Never
            // override conflicting identity, currency, amount, or a refused grant.
            if(!credit&&(r.http===404||lookup.reason==="missing_identity")){
              const list=await provider("invoices?direction=outbound&limit=50&offset=0","GET");
              if(list.http!==200)return unavailable(httpReason(list.http));
              const found=findOutbound(list.data,saved);
              if(found.reason!=="not_found"||r.http===404)lookup=found;
            }
          }catch(error){
            return unavailable(error instanceof SyntaxError||error?.message==="response_too_large"?"invalid_response":"network");
          }
          if(!lookup.document)return unavailable(lookup.reason);
          const d=lookup.document;
          const amounts=readContractTotal(d,identity),tracking=parseTracking(d,identity,true);
          if(amounts.reason==="identity_not_verified"||tracking.reason==="identity_mismatch")return unavailable("identity_conflict");
          // Sandbox TDD states are simulated and never evidence of a live filing.
          const tax=["reporting","reported","rejected","withdrawn","unresolved"].includes(d.tdd_status)
            ?"simulated_"+d.tdd_status:d.tdd_status==="not_reported"?"not_reported":d.tdd_status==null?"unavailable":"unexpected";
          return {tracking,amounts,tax,failed:d.status==="failed"};
        },
        async verify(saved){
          if(!await stillAllowed())throw Error("authorization_changed");
          const proof=await verifyXml(row,key,saved);
          const sha=typeof proof?.sha256==="string"&&/^[a-f0-9]{64}$/.test(proof.sha256)?proof.sha256:null;
          return {sha,evidence:sha?sanitizedXmlEvidence(proof.evidence,saved):{status:"unavailable"}};
        }
      };
    }
  };
}
