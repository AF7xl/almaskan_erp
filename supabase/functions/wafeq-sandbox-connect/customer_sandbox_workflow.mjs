import {mapPercentageFinancials} from "./percentage_mapper.mjs";
import {readContractTotal} from "./contract_reconciliation.mjs";
import {readSubmissionReceipt,matchRecoveredDocument} from "./submission_recovery.mjs";
import {sandboxRoute,checkValidation,inspectDocument,findOutbound,strictDocument,sanitizedXmlEvidence} from "./customer_sandbox_evidence.mjs";

const TABLE="erp_wafeq_sandbox_documents";
const uuid=v=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
const eq=v=>"eq."+v;
const day=ms=>new Date(ms+14400000).toISOString().slice(0,10);
const activeStates=["draft","invalid","validated"];
const fields=["id","company_id","source_invoice_id","source_version","source_invoice_number","source_kind","invoice_number","scenario","document_kind","parent_sandbox_id","revision","net_fils","vat_fils","total_fils","status","validation_errors","validation_warnings","validated_at","validation_contract_version","validation_route","document_id","submission_status","delivery_status","provider_document_status","amount_status","observed_total_fils","tracking_state","tracking_reason","tracking_checked_at","tax_observation","xml_status","xml_checked_at","xml_result","created_at","updated_at"];
const visible=s=>Object.fromEntries(fields.map(k=>[k,s[k]??null]));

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

const sameCopy=(a,b)=>b&&Object.keys(b).every(k=>a[k]===b[k]);
const validationFresh=(s,now)=>Number.isFinite(Date.parse(s.validated_at))&&now-Date.parse(s.validated_at)>=0&&now-Date.parse(s.validated_at)<15*60*1000;
export function createCustomerSandboxWorkflow({rest,loadSource,allowed,getConnection,getKey,parseTracking,verifyXml=async()=>null,fetcher=fetch,clock=Date.now,newId=()=>crypto.randomUUID()}){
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
    if(action==="sandbox_practice_prepare"){
      if(data.confirmed!==true)return response("confirmation_required");
      const scenario=data.scenario??"delivery";
      if(!sandboxRoute(scenario,row.tin))return response("unsupported_scenario");
      const filters={source_kind:"eq.practice",document_kind:"eq.invoice",scenario:eq(scenario)};
      let existing=await one(filters);
      if(existing)return output("already_prepared",existing);
      const copy=buildStandalonePractice(row,newId(),day(clock()),scenario);
      if(!copy||!await stillAllowed())return response("permission_required");
      try{existing=(await rest(TABLE,{},"POST",{...copy,status:"draft"}))[0];}catch{existing=await one(filters);}
      return existing?output("prepared",existing):response("unavailable");
    }
    if(action==="sandbox_invoice_prepare"){
      if(data.confirmed!==true||!uuid(data.invoice_id))return response("confirmation_required");
      const scenario=data.scenario??"delivery";
      if(!sandboxRoute(scenario,row.tin))return response("unsupported_scenario");
      const source=await loadSource(company,data.invoice_id);
      const copy=buildSandboxCopy(source,row,newId(),scenario);
      if(!copy)return response("unsupported_invoice");
      const filters={source_invoice_id:eq(copy.source_invoice_id),source_version:eq(copy.source_version),scenario:eq(scenario),document_kind:"eq.invoice"};
      let existing=await one(filters);
      if(existing)return output("already_prepared",existing);
      if(!await stillAllowed())return response("permission_required");
      try{existing=(await rest(TABLE,{},"POST",{...copy,status:"draft"}))[0];}catch{existing=await one(filters);}
      return existing?output("prepared",existing):response("unavailable");
    }
    const originalUncredited=async(original)=>{
      if(!original||!/^inv_[A-Za-z0-9_-]{1,100}$/.test(original.document_id??""))return false;
      try{
        const r=await provider("invoices/"+encodeURIComponent(original.document_id),"GET");
        const d=r.http===200?strictDocument(r.data,original):null;
        return !!d&&["forwarded","delivered_confirmed"].includes(d.delivery_status)&&["not_reported","reported"].includes(d.tdd_status)&&!d.credited_by_invoice_number&&readContractTotal(d,{...original,source_id:original.id}).status==="total_matched";
      }catch{return false;}
    };
    if(action==="sandbox_credit_prepare"){
      if(data.confirmed!==true||!uuid(data.sandbox_id))return response("confirmation_required");
      const original=await one({id:eq(data.sandbox_id)});
      if(!original||original.document_kind!=="invoice")return response("credit_original_required");
      const filters={parent_sandbox_id:eq(original.id),document_kind:"eq.credit_note"};
      let existing=await one(filters);
      if(existing)return output("already_prepared",existing);
      const copy=buildSandboxCredit(original,row,newId(),day(clock()));
      if(!copy||!await originalUncredited(original)||!await stillAllowed())return response("credit_original_required");
      try{existing=(await rest(TABLE,{},"POST",{...copy,status:"draft"}))[0];}catch{existing=await one(filters);}
      return existing?output("credit_prepared",existing):response("unavailable");
    }
    if(!uuid(data.sandbox_id))return response("invalid_document");
    let saved=await one({id:eq(data.sandbox_id)});
    if(!saved)return response("document_unavailable");
    const route=sandboxRoute(saved.scenario,row.tin);
    if(!route)return response("unsupported_scenario");
    const credit=saved.document_kind==="credit_note",endpoint=credit?"credit-notes":"invoices";
    const sourceMatches=async()=>{
      if(!credit){
        if(saved.source_kind==="practice")return sameCopy(saved,buildStandalonePractice(row,saved.id,JSON.parse(saved.payload).issue_date,saved.scenario));
        if(saved.source_kind!=="erp_invoice")return false;
        return sameCopy(saved,buildSandboxCopy(await loadSource(company,saved.source_invoice_id),row,saved.id,saved.scenario));
      }
      if(!uuid(saved.parent_sandbox_id))return false;
      const original=await one({id:eq(saved.parent_sandbox_id)});
      return sameCopy(saved,buildSandboxCredit(original,row,saved.id,JSON.parse(saved.payload).issue_date))&&await originalUncredited(original);
    };
    const identity={...saved,source_id:saved.id};
    if(action==="sandbox_invoice_validate"){
      if(!activeStates.includes(saved.status))return output("already_submitted",saved);
      if(!await sourceMatches())return output("source_changed",saved);
      // Invalidate before the external call, so an uncertain revalidation
      // cannot leave an earlier validation eligible for submission.
      const cleared=await change(saved,{status:"invalid",validated_at:null,validation_contract_version:0,validation_route:null,validation_errors:[],validation_warnings:[]});
      if(!cleared)return response("refresh_required");
      saved=cleared;
      let result;
      try{result=await provider(endpoint+"/validate","POST",saved.payload);}
      catch{return output("validation_unavailable",saved);}
      if(!await stillAllowed())return response("permission_required");
      if(!await sourceMatches())return output("source_changed",saved);
      const check=checkValidation(result.data,result.http,saved,JSON.parse(saved.payload),route);
      // A failed revalidation cannot leave an earlier successful validation usable.
      const changed=await change(saved,{status:check.valid?"validated":"invalid",validated_at:check.valid?now():null,validation_contract_version:check.valid?2:0,validation_route:check.observedRoute,validation_errors:check.errors,validation_warnings:check.warnings});
      return changed?output(check.outcome,changed):response("refresh_required");
    }
    if(action==="sandbox_invoice_submit"){
      if(data.confirmed!==true)return output("confirmation_required",saved);
      if(saved.status!=="validated")return output("already_reserved_or_not_validated",saved);
      if(saved.validation_contract_version!==2||saved.validation_route!==route.route||route.route==="directory_unavailable")return output("validation_required",saved);
      if(!Number.isInteger(data.validation_revision)||data.validation_revision!==saved.revision)return output("validation_changed",saved);
      if(!validationFresh(saved,clock()))return output("validation_expired",saved);
      if(!await sourceMatches()||!await stillAllowed())return output("source_changed",saved);
      const claimed=await change(saved,{status:"submitting"});
      if(!claimed)return response("refresh_required");
      saved=claimed;
      const uncertain=async()=>{try{const changed=await change(saved,{status:"uncertain"});return output("submission_unconfirmed",changed??saved);}catch{return response("submission_unconfirmed");}};
      try{
        if(!validationFresh(saved,clock())||!await sourceMatches()||!await stillAllowed())return uncertain();
        const r=await provider(endpoint,"POST",saved.payload,{"Idempotency-Key":saved.idempotency_key,Prefer:"respond-async"});
        const receipt=readSubmissionReceipt(r.http,r.data);
        if(!receipt||(r.data.invoice_id!=null&&r.data.invoice_id!==saved.invoice_number))return uncertain();
        const changed=await change(saved,{status:"accepted",document_id:receipt.document_id,submission_status:receipt.status});
        const expected=route.route==="reporting_only"?receipt.status==="reporting_only":["queued","delivered"].includes(receipt.status);
        return changed?output(expected?"accepted":"submission_needs_review",changed):response("submission_unconfirmed");
      }catch{return uncertain();}
    }
    if(action==="sandbox_invoice_recover"){
      if(!["submitting","uncertain"].includes(saved.status)||saved.document_id)return output("not_eligible",saved);
      const r=await provider("submissions/receipt","GET",undefined,{"Idempotency-Key":saved.idempotency_key});
      const receipt=readSubmissionReceipt(r.http,r.data);
      if(!receipt||(r.data.invoice_id!=null&&r.data.invoice_id!==saved.invoice_number))return output("receipt_unconfirmed",saved);
      const detail=await provider("invoices/"+encodeURIComponent(receipt.document_id),"GET");
      const matched=detail.http===200?strictDocument(detail.data,{...saved,document_id:receipt.document_id}):null;
      if(!matched||!matchRecoveredDocument(matched,identity,receipt.document_id))return output("receipt_unconfirmed",saved);
      if(!await stillAllowed())return response("permission_required");
      const changed=await change(saved,{status:"accepted",document_id:receipt.document_id,submission_status:receipt.status});
      return changed?output("receipt_recovered",changed):response("refresh_required");
    }
    if(action==="sandbox_invoice_track"){
      if(saved.status!=="accepted"||!/^inv_[A-Za-z0-9_-]+$/.test(saved.document_id??""))return output("not_eligible",saved);
      const unavailable=async reason=>{
        if(!await stillAllowed())return response("permission_required");
        const changed=await change(saved,{tracking_state:"unavailable",tracking_reason:reason,tracking_checked_at:now()});
        return changed?output("tracking_unavailable",changed):response("refresh_required");
      };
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
      const routeConflict=tracking.reason===null&&((route.route==="reporting_only")!==(tracking.delivery_status==="not_applicable"));
      const review=amounts.status==="mismatch"?"amount_mismatch":
        ["unexpected","simulated_rejected","simulated_withdrawn","simulated_unresolved"].includes(tax)?"report_problem":
        ["failed","rejected","attention_required"].includes(tracking.delivery_status)?"delivery_problem":
        d.status==="failed"||saved.submission_status==="failed"?"document_problem":routeConflict?"route_conflict":null;
      const reason=review??(amounts.status!=="total_matched"?"missing_amount":
        tracking.reason!==null?"missing_delivery":tax==="unavailable"?"missing_report":
        tax==="simulated_reporting"?"report_pending":null);
      const updates={tracking_state:review?"needs_review":reason?"unavailable":"verified",
        tracking_reason:reason,tracking_checked_at:now(),tax_observation:tax};
      if(["total_matched","mismatch"].includes(amounts.status)){updates.amount_status=amounts.status;updates.observed_total_fils=amounts.observed_total_fils;}
      else if(saved.amount_status==="pending")updates.amount_status="unavailable";
      if(tracking.reason===null){updates.delivery_status=tracking.delivery_status;updates.provider_document_status=tracking.provider_document_status??null;}
      if(!await stillAllowed())return response("permission_required");
      const changed=await change(saved,updates);
      return changed?output(review?"tracking_needs_review":reason?"tracking_unavailable":"tracked",changed):response("refresh_required");
    }
    if(action==="sandbox_invoice_verify_xml"){
      if(saved.status!=="accepted"||!/^inv_[A-Za-z0-9_-]{1,100}$/.test(saved.document_id??""))return output("not_eligible",saved);
      if(route.route!=="delivery"||credit)return output("xml_route_not_supported",saved);
      if(saved.tracking_state!=="verified"||saved.amount_status!=="total_matched")return output("tracking_required",saved);
      if(!await stillAllowed())return response("permission_required");
      let proof;
      try{proof=await verifyXml(row,key,saved);}catch{/* Do not store raw provider errors. */}
      if(!await stillAllowed())return response("permission_required");
      const sha=typeof proof?.sha256==="string"&&/^[a-f0-9]{64}$/.test(proof.sha256)?proof.sha256:null;
      const evidence=sha?sanitizedXmlEvidence(proof.evidence,saved):{status:"unavailable"};
      // Never discard an earlier observed XML mismatch or replace its hash.
      if(saved.xml_sha256&&sha&&saved.xml_sha256!==sha){
        const changed=await change(saved,{xml_status:"mismatch",xml_checked_at:now(),xml_result:{...saved.xml_result,status:"mismatch",reason:"provider_xml_changed"}});
        return changed?output("xml_changed",changed):response("refresh_required");
      }
      if(saved.xml_status==="mismatch"||(saved.xml_status==="matched"&&evidence.status==="unavailable"))return output("xml_previous_evidence",saved);
      const changed=await change(saved,{xml_status:evidence.status,xml_checked_at:now(),xml_sha256:sha,xml_result:evidence});
      return changed?output(evidence.status==="matched"?"xml_matched":evidence.status==="mismatch"?"xml_mismatch":"xml_unavailable",changed):response("refresh_required");
    }
    return response("invalid_action");
  };
}
