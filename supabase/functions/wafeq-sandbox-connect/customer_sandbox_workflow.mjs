import {mapPercentageFinancials} from "./percentage_mapper.mjs";
import {readContractTotal} from "./contract_reconciliation.mjs";
import {readSubmissionReceipt,matchRecoveredDocument} from "./submission_recovery.mjs";

const TABLE="erp_wafeq_sandbox_documents";
const uuid=v=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
const eq=v=>"eq."+v;
const day=ms=>new Date(ms+14400000).toISOString().slice(0,10);
const activeStates=["draft","invalid","validated"];
const codes=items=>items.slice(0,20).map(x=>typeof x?.code==="string"&&/^[A-Za-z0-9:_-]{1,100}$/.test(x.code)?x.code:"unknown");
const fields=["id","company_id","source_invoice_id","source_version","source_invoice_number","invoice_number","net_fils","vat_fils","total_fils","status","validation_errors","validation_warnings","validated_at","document_id","submission_status","delivery_status","provider_document_status","amount_status","observed_total_fils","created_at","updated_at"];
const visible=s=>Object.fromEntries(fields.map(k=>[k,s[k]??null]));

// Only copy reconciled amount, tax rate and issue date. Never transmit customer
// names, TRNs, addresses, project references, invoice numbers or descriptions.
export function buildSandboxCopy(source,connection,id){
  if(!uuid(id)||!uuid(source?.id)||source?.company_id!==connection?.company_id||
     !Number.isInteger(source.version)||source.version<0||
     typeof source.invoice_number!=="string"||!source.invoice_number.trim()||source.invoice_number.length>250||
     !/^1\d{9}$/.test(connection.tin??"")||!Number.isFinite(Date.parse(source.issued_at)))return null;
  const f=mapPercentageFinancials(source);
  if(!f.ok)return null;
  const buyerTin=connection.tin==="1999200000"?"1999200001":"1999200000";
  const issue=Date.parse(source.issued_at),number="SBX-"+id;
  const payload={invoice_number:number,source_id:id,issue_date:day(issue),due_date:day(issue+30*86400000),currency:"AED",
    customer:{id:"0235:"+buyerTin,name:"InfitBooks Sandbox Buyer",vat_number:buyerTin+"00003",
      legal_registration:{type:"TL",id:"TEST-10001",authority:"Dubai Economy and Tourism"},
      address:{street:"Test Street 1",city:"Dubai",country:"AE",country_subentity:"DXB"}},
    line_items:[{...f.line,description:f.rawPercent+"% Sandbox construction service"}]};
  return {id,company_id:connection.company_id,connection_attempt_id:connection.attempt_id,taxpayer_id:connection.taxpayer_id,
    grant_id:connection.grant_id,source_invoice_id:source.id,source_version:source.version,source_invoice_number:source.invoice_number,
    invoice_number:number,idempotency_key:number,payload:JSON.stringify(payload),net_fils:f.net,vat_fils:f.tax,total_fils:f.total};
}

const sameCopy=(a,b)=>b&&Object.keys(b).every(k=>a[k]===b[k]);
const validationFresh=(s,now)=>Number.isFinite(Date.parse(s.validated_at))&&now-Date.parse(s.validated_at)>=0&&now-Date.parse(s.validated_at)<15*60*1000;
export function createCustomerSandboxWorkflow({rest,loadSource,allowed,getConnection,getKey,parseTracking,fetcher=fetch,clock=Date.now,newId=()=>crypto.randomUUID()}){
  return async (user,company,action,data)=>{
    const response=(operation_status,extra={})=>({environment:"sandbox",send_enabled:false,operation_status,...extra});
    const row=await getConnection(company);
    const key=getKey();
    const connectionOK=r=>r?.company_id===company&&r.status==="authorized"&&uuid(r.attempt_id)&&
      /^txpay_[A-Za-z0-9_-]+$/.test(r.taxpayer_id??"")&&/^tgr_[A-Za-z0-9_-]+$/.test(r.grant_id??"")&&
      /^1\d{9}$/.test(r.tin??"")&&Array.isArray(r.approved_scopes)&&r.approved_scopes.includes("invoices:read")&&r.approved_scopes.includes("invoices:write");
    const stillAllowed=async()=>{
      if(!await allowed(user,company))return false;
      const latest=await getConnection(company);
      return connectionOK(latest)&&latest.attempt_id===row?.attempt_id&&latest.grant_id===row?.grant_id&&latest.taxpayer_id===row?.taxpayer_id&&latest.tin===row?.tin;
    };
    if(!await allowed(user,company))return response("access_denied");
    // Listing saved local evidence is safe even while disconnected.
    if(action==="sandbox_invoice_list"){
      const rows=await rest(TABLE,{company_id:eq(company),order:"created_at.desc,id.desc",limit:"101"});
      if(!await allowed(user,company))return response("access_denied");
      return response("listed",{documents:rows.filter(s=>s.company_id===company).slice(0,100).map(s=>({...visible(s),
        connection_matches:connectionOK(row)&&s.connection_attempt_id===row.attempt_id&&s.grant_id===row.grant_id&&s.taxpayer_id===row.taxpayer_id})),truncated:rows.length>100,
        connection_ready:connectionOK(row)&&/^pk_test_[A-Za-z0-9_-]+$/.test(key??"")});
    }
    if(!connectionOK(row)||!await stillAllowed())return response("permission_required");
    if(!/^pk_test_[A-Za-z0-9_-]+$/.test(key??""))return response("setup_required");
    const scope={company_id:eq(company),connection_attempt_id:eq(row.attempt_id),grant_id:eq(row.grant_id),taxpayer_id:eq(row.taxpayer_id)};
    const one=async filters=>(await rest(TABLE,{...scope,...filters,limit:"1"}))[0];
    const now=()=>new Date(clock()).toISOString();
    const change=async(s,updates)=>(await rest(TABLE,{...scope,id:eq(s.id),revision:eq(s.revision),status:eq(s.status)},"PATCH",{...updates,revision:s.revision+1,updated_at:now()}))[0];
    const output=async(status,s)=>await stillAllowed()?response(status,s?{document:{...visible(s),connection_matches:true}}:{}):response("access_denied");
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
    if(action==="sandbox_invoice_prepare"){
      if(data.confirmed!==true||!uuid(data.invoice_id))return response("confirmation_required");
      const source=await loadSource(company,data.invoice_id);
      const copy=buildSandboxCopy(source,row,newId());
      if(!copy)return response("unsupported_invoice");
      const filters={source_invoice_id:eq(copy.source_invoice_id),source_version:eq(copy.source_version)};
      let existing=await one(filters);
      if(existing)return output("already_prepared",existing);
      if(!await stillAllowed())return response("permission_required");
      try{existing=(await rest(TABLE,{},"POST",{...copy,status:"draft"}))[0];}catch{existing=await one(filters);}
      return existing?output("prepared",existing):response("unavailable");
    }
    if(!uuid(data.sandbox_id))return response("invalid_document");
    let saved=await one({id:eq(data.sandbox_id)});
    if(!saved)return response("document_unavailable");
    const sourceMatches=async()=>sameCopy(saved,buildSandboxCopy(await loadSource(company,saved.source_invoice_id),row,saved.id));
    const identity={...saved,source_id:saved.id};
    if(action==="sandbox_invoice_validate"){
      if(!activeStates.includes(saved.status))return output("already_submitted",saved);
      if(!await sourceMatches())return output("source_changed",saved);
      // Invalidate before the external call, so an uncertain revalidation
      // cannot leave an earlier validation eligible for submission.
      const cleared=await change(saved,{status:"invalid",validated_at:null,validation_errors:[],validation_warnings:[]});
      if(!cleared)return response("refresh_required");
      saved=cleared;
      let result;
      try{result=await provider("invoices/validate","POST",saved.payload);}
      catch{return output("validation_unavailable",saved);}
      if(!await stillAllowed())return response("permission_required");
      if(!await sourceMatches())return output("source_changed",saved);
      const v=result.data,p=JSON.parse(saved.payload);
      const recognized=result.http===200&&v?.invoice_id===saved.invoice_number&&typeof v.valid==="boolean"&&Array.isArray(v.errors)&&Array.isArray(v.warnings);
      const errors=recognized?codes(v.errors):[],warnings=recognized?codes(v.warnings):[];
      const valid=recognized&&v.valid&&v.errors.length===0&&v.warnings.length===0&&v.invoice_type_code==="380"&&v.route==="delivery"&&v.effective_recipient_id===p.customer.id;
      // A failed revalidation cannot leave an earlier successful validation usable.
      const changed=await change(saved,{status:valid?"validated":"invalid",validated_at:valid?now():null,validation_errors:errors,validation_warnings:warnings});
      return changed?output(valid?"validated":recognized?"validation_rejected":"validation_unavailable",changed):response("refresh_required");
    }
    if(action==="sandbox_invoice_submit"){
      if(data.confirmed!==true)return output("confirmation_required",saved);
      if(saved.status!=="validated")return output("already_reserved_or_not_validated",saved);
      if(!validationFresh(saved,clock()))return output("validation_expired",saved);
      if(!await sourceMatches()||!await stillAllowed())return output("source_changed",saved);
      const claimed=await change(saved,{status:"submitting"});
      if(!claimed)return response("refresh_required");
      saved=claimed;
      const uncertain=async()=>{try{const changed=await change(saved,{status:"uncertain"});return output("submission_unconfirmed",changed??saved);}catch{return response("submission_unconfirmed");}};
      try{
        if(!await sourceMatches()||!await stillAllowed())return uncertain();
        const r=await provider("invoices","POST",saved.payload,{"Idempotency-Key":saved.idempotency_key,Prefer:"respond-async"});
        const receipt=readSubmissionReceipt(r.http,r.data);
        if(!receipt)return uncertain();
        const changed=await change(saved,{status:"accepted",document_id:receipt.document_id,submission_status:receipt.status});
        return changed?output("accepted",changed):response("submission_unconfirmed");
      }catch{return uncertain();}
    }
    if(action==="sandbox_invoice_recover"){
      if(!["submitting","uncertain"].includes(saved.status)||saved.document_id)return output("not_eligible",saved);
      const r=await provider("submissions/receipt","GET",undefined,{"Idempotency-Key":saved.idempotency_key});
      const receipt=readSubmissionReceipt(r.http,r.data);
      if(!receipt)return output("receipt_unconfirmed",saved);
      const detail=await provider("invoices/"+encodeURIComponent(receipt.document_id),"GET");
      if(detail.http!==200||!matchRecoveredDocument(detail.data,identity,receipt.document_id))return output("receipt_unconfirmed",saved);
      if(!await stillAllowed())return response("permission_required");
      const changed=await change(saved,{status:"accepted",document_id:receipt.document_id,submission_status:receipt.status});
      return changed?output("receipt_recovered",changed):response("refresh_required");
    }
    if(action==="sandbox_invoice_track"){
      if(saved.status!=="accepted"||!/^inv_[A-Za-z0-9_-]+$/.test(saved.document_id??""))return output("not_eligible",saved);
      const r=await provider("invoices/"+encodeURIComponent(saved.document_id),"GET");
      if(r.http!==200)return output("tracking_unavailable",saved);
      const amounts=readContractTotal(r.data,identity),tracking=parseTracking(r.data,identity,true);
      if(amounts.reason==="identity_not_verified"||tracking.reason==="identity_mismatch")return output("tracking_unavailable",saved);
      const updates={};
      if(["total_matched","mismatch"].includes(amounts.status)){updates.amount_status=amounts.status;updates.observed_total_fils=amounts.observed_total_fils;}
      else if(saved.amount_status==="pending")updates.amount_status="unavailable";
      if(tracking.reason===null){updates.delivery_status=tracking.delivery_status;updates.provider_document_status=tracking.provider_document_status??null;}
      if(!await stillAllowed())return response("permission_required");
      const changed=await change(saved,updates);
      return changed?output("tracked",changed):response("refresh_required");
    }
    return response("invalid_action");
  };
}
