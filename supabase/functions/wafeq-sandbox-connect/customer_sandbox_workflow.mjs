// Shared account isolation, review, reservation, reconciliation and retry policy.
// The server selects one adapter and its dedicated document store per deployment.
const uuid=v=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
const eq=v=>"eq."+v;
const day=ms=>new Date(ms+14400000).toISOString().slice(0,10);
const activeStates=["draft","invalid","validated"];
const deliveryStates=new Set(["queued","sending","retrying","sent","received_by_ap","forwarded","delivered_confirmed","rejected","failed","attention_required","not_applicable"]);
const taxStates=new Set(["not_reported","simulated_reported","simulated_reporting","simulated_rejected","simulated_unresolved","simulated_withdrawn","unexpected","unavailable"]);
const fields=["id","company_id","source_invoice_id","source_version","source_invoice_number","source_kind","invoice_number","scenario","document_kind","parent_sandbox_id","revision","net_fils","vat_fils","total_fils","status","validation_errors","validation_warnings","validated_at","validation_contract_version","validation_route","document_id","submission_status","delivery_status","provider_document_status","amount_status","observed_total_fils","tracking_state","tracking_reason","tracking_checked_at","tax_observation","xml_status","xml_checked_at","xml_result","created_at","updated_at"];
const visible=s=>Object.fromEntries(fields.map(k=>[k,s[k]??null]));

const sameCopy=(a,b)=>b&&Object.keys(b).every(k=>a[k]===b[k]);
const validationFresh=(s,now)=>Number.isFinite(Date.parse(s.validated_at))&&now-Date.parse(s.validated_at)>=0&&now-Date.parse(s.validated_at)<15*60*1000;
export function createCustomerSandboxWorkflow({rest,loadSource,allowed,getConnection,provider,clock=Date.now,newId=()=>crypto.randomUUID()}){
  if(provider?.environment!=="sandbox"||!/^erp_[a-z0-9_]+_sandbox_documents$/.test(provider.table)||
      !/^[a-z0-9_]+$/.test(provider.id)||provider.table!=="erp_"+provider.id+"_sandbox_documents"){
    throw Error("Invalid sandbox provider store");
  }
  const validReceipt=r=>r&&provider.validReference(r.document_id)&&["queued","delivered","reporting_only","failed"].includes(r.status);
  const {table:TABLE,buildSandboxCopy,buildStandalonePractice,buildSandboxCredit,sandboxRoute}=provider;
  return async (user,company,action,data)=>{
    if(["provider","provider_id","environment","endpoint","table"].some(k=>Object.hasOwn(data,k)))return {environment:"sandbox",send_enabled:false,operation_status:"invalid_request"};
    const response=(operation_status,extra={})=>({environment:"sandbox",send_enabled:false,operation_status,...extra});
    const row=await getConnection(company);
    const connectionOK=r=>r?.company_id===company&&r.status==="authorized"&&uuid(r.attempt_id)&&provider.authorized(r);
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
        validation_current:s.status==="validated"&&s.validation_contract_version===2&&s.validation_route===s.scenario&&validationFresh(s,clock()),
        connection_matches:connectionOK(row)&&s.connection_attempt_id===row.attempt_id&&s.grant_id===row.grant_id&&s.taxpayer_id===row.taxpayer_id})),truncated:rows.length>100,
        connection_ready:connectionOK(row)&&provider.configured===true});
    }
    if(!connectionOK(row)||!await stillAllowed())return response("permission_required");
    if(provider.configured!==true)return response("setup_required");
    const scope={company_id:eq(company),connection_attempt_id:eq(row.attempt_id),grant_id:eq(row.grant_id),taxpayer_id:eq(row.taxpayer_id)};
    const one=async filters=>(await rest(TABLE,{...scope,...filters,limit:"1"}))[0];
    const now=()=>new Date(clock()).toISOString();
    const change=async(s,updates)=>(await rest(TABLE,{...scope,id:eq(s.id),revision:eq(s.revision),status:eq(s.status)},"PATCH",{...updates,revision:s.revision+1,updated_at:now()}))[0];
    const output=async(status,s)=>await stillAllowed()?response(status,s?{document:{...visible(s),connection_matches:true}}:{}):response("access_denied");
    const service=provider.bind(row,stillAllowed);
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
    const {originalUncredited}=service;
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
    const credit=saved.document_kind==="credit_note";
    const sourceMatches=async()=>{
      if(!credit){
        if(saved.source_kind==="practice")return sameCopy(saved,buildStandalonePractice(row,saved.id,provider.issueDate(saved),saved.scenario));
        if(saved.source_kind!=="erp_invoice")return false;
        return sameCopy(saved,buildSandboxCopy(await loadSource(company,saved.source_invoice_id),row,saved.id,saved.scenario));
      }
      if(!uuid(saved.parent_sandbox_id))return false;
      const original=await one({id:eq(saved.parent_sandbox_id)});
      return sameCopy(saved,buildSandboxCredit(original,row,saved.id,provider.issueDate(saved)))&&await originalUncredited(original);
    };
    if(action==="sandbox_invoice_validate"){
      if(!activeStates.includes(saved.status))return output("already_submitted",saved);
      if(!await sourceMatches())return output("source_changed",saved);
      // Invalidate before the external call, so an uncertain revalidation
      // cannot leave an earlier validation eligible for submission.
      const cleared=await change(saved,{status:"invalid",validated_at:null,validation_contract_version:0,validation_route:null,validation_errors:[],validation_warnings:[]});
      if(!cleared)return response("refresh_required");
      saved=cleared;
      let check;
      try{check=await service.validate(saved,route);}
      catch{return output("validation_unavailable",saved);}
      if(!await stillAllowed())return response("permission_required");
      if(!await sourceMatches())return output("source_changed",saved);
      if(typeof check?.valid!=="boolean"||!Array.isArray(check.errors)||!Array.isArray(check.warnings)||
          check.valid!==(check.outcome==="validated")||
          (check.valid&&(check.errors.length||check.warnings.length||check.observedRoute!==route.route||route.route==="directory_unavailable"))){
        return output("validation_unavailable",saved);
      }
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
        const receipt=await service.submit(saved);
        if(!validReceipt(receipt))return uncertain();
        const changed=await change(saved,{status:"accepted",document_id:receipt.document_id,submission_status:receipt.status});
        const expected=route.route==="reporting_only"?receipt.status==="reporting_only":["queued","delivered"].includes(receipt.status);
        return changed?output(expected?"accepted":"submission_needs_review",changed):response("submission_unconfirmed");
      }catch{return uncertain();}
    }
    if(action==="sandbox_invoice_recover"){
      if(!["submitting","uncertain"].includes(saved.status)||saved.document_id)return output("not_eligible",saved);
      const receipt=await service.recover(saved);
      if(!validReceipt(receipt))return output("receipt_unconfirmed",saved);
      if(!await stillAllowed())return response("permission_required");
      const changed=await change(saved,{status:"accepted",document_id:receipt.document_id,submission_status:receipt.status});
      return changed?output("receipt_recovered",changed):response("refresh_required");
    }
    if(action==="sandbox_invoice_track"){
      if(saved.status!=="accepted"||!provider.validReference(saved.document_id))return output("not_eligible",saved);
      const unavailable=async reason=>{
        if(!await stillAllowed())return response("permission_required");
        const changed=await change(saved,{tracking_state:"unavailable",tracking_reason:reason,tracking_checked_at:now()});
        return changed?output("tracking_unavailable",changed):response("refresh_required");
      };
      let result;
      try{result=await service.track(saved);}catch{return unavailable("network");}
      if(!result)return unavailable("invalid_response");
      if(result.failure)return unavailable(result.failure);
      const {amounts,tracking,tax}=result;
      if(!amounts||!tracking||!taxStates.has(tax))return unavailable("invalid_response");
      if(amounts.status==="total_matched"&&(!Number.isSafeInteger(amounts.observed_total_fils)||
          amounts.observed_total_fils!==saved.total_fils))return unavailable("amount_conflict");
      if(tracking.reason===null&&!deliveryStates.has(tracking.delivery_status))return unavailable("missing_delivery");
      const routeConflict=tracking.reason===null&&((route.route==="reporting_only")!==(tracking.delivery_status==="not_applicable"));
      const review=amounts.status==="mismatch"?"amount_mismatch":
        ["unexpected","simulated_rejected","simulated_withdrawn","simulated_unresolved"].includes(tax)?"report_problem":
        ["failed","rejected","attention_required"].includes(tracking.delivery_status)?"delivery_problem":
        result.failed||saved.submission_status==="failed"?"document_problem":routeConflict?"route_conflict":null;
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
      if(saved.status!=="accepted"||!provider.validReference(saved.document_id))return output("not_eligible",saved);
      if(route.route!=="delivery"||credit)return output("xml_route_not_supported",saved);
      if(saved.tracking_state!=="verified"||saved.amount_status!=="total_matched")return output("tracking_required",saved);
      if(!await stillAllowed())return response("permission_required");
      let sha=null,evidence={status:"unavailable"};
      try{({sha,evidence}=await service.verify(saved));}catch{/* Do not store raw provider errors. */}
      if(!await stillAllowed())return response("permission_required");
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
