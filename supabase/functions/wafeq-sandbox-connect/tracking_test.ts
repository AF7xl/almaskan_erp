import { parseTracking } from "./tracking.ts";
const sample={document_id:"inv_test",invoice_number:"ERP-TEST-example"};
function check(condition:boolean){if(!condition)throw new Error("tracking assertion failed");}
Deno.test("known delivery survives unexpected or missing tax status",()=>{
  for(const tdd of ["pending",null,undefined,{}, "secret-like-unrecognized"]){
    const r=parseTracking({document_id:"inv_test",delivery_status:"sent",tdd_status:tdd},sample);
    check(r.reason===null&&r.delivery_status==="sent"&&r.tdd_status===null);
    check(r.tax_reason===(tdd==null?"tax_status_not_returned":"unexpected_tax_status"));
    if(tdd==="secret-like-unrecognized")check(r.observed_tax_status==="unrecognized");
  }
});
Deno.test("expected sandbox status is preserved, not inferred",()=>{
  const r=parseTracking({document_id:"inv_test",delivery_status:"delivered_confirmed",tdd_status:"not_reported"},sample);
  check(r.reason===null&&r.tdd_status==="not_reported"&&r.tax_reason===null);
});
Deno.test("foreign documents and unknown delivery fail closed",()=>{
  check(parseTracking({document_id:"inv_other",delivery_status:"sent",tdd_status:"not_reported"},sample).reason==="identity_mismatch");
  check(parseTracking({delivery_status:"sent"},sample,true).reason==="document_not_matched");
  check(parseTracking({document_id:"inv_test",delivery_status:"mystery"},sample).reason==="delivery_status_missing_or_unknown");
});

Deno.test("reported is stored only as simulated sandbox observation, never real FTA success",()=>{
  const r=parseTracking({document_id:"inv_test",status:"delivered",delivery_status:"forwarded",tdd_status:"reported"},sample);
  check(r.reason===null&&r.delivery_status==="forwarded"&&r.provider_document_status==="delivered"&&r.sandbox_tax_response==="reported"&&r.tdd_status===null&&r.tax_reason===null);
});
