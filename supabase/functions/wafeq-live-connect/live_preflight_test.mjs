import test from "node:test";
import assert from "node:assert/strict";
import {compareRegisteredSeller,readReachability,checkLocalArchive} from "./live_preflight.mjs";
const company={legal_name:"Synthetic Seller",trn:"199000000100003",address:"Synthetic street"};
const profile={street:"Synthetic street",city:"Sharjah",emirate:"SHJ"};
const registered={legal_name:company.legal_name,vat_number:company.trn,address:{street:profile.street,city:profile.city,country:"AE",country_subentity:"SHJ"}};
test("registered seller must match exact legal name, VAT number and structured address",()=>{
 assert.equal(compareRegisteredSeller(registered,company,profile),"matched");
 assert.equal(compareRegisteredSeller({profile:registered},company,profile),"matched");
 assert.equal(compareRegisteredSeller({...registered,vat_number:"199000000200003"},company,profile),"mismatch");
 assert.equal(compareRegisteredSeller({...registered,address:null},company,profile),"unconfirmed");
 assert.equal(compareRegisteredSeller({...registered,address:{...registered.address,city:"Dubai"}},company,profile),"mismatch");
});
test("unknown recipient result never counts as unreachable or verified",()=>{
 assert.equal(readReachability({reachable:true,error:null},"0235:1990000002"),"reachable");
 assert.equal(readReachability({reachable:false,error:null},"0235:1990000002"),"not_reachable");
 assert.equal(readReachability({reachable:false,error:"timeout"},"0235:1990000002"),"unknown");
 assert.equal(readReachability({reachable:true,participant_id:"0235:1990000003"},"0235:1990000002"),"unknown");
});
const saved={id:"draft",invoice_id:"invoice",content_sha256:"fingerprint",evidence:{draft_status:"draft_prepared",send_enabled:false,net_fils:123457,vat_fils:6173,total_fils:129630,seller_snapshot:{name:company.legal_name,trn:company.trn,address:company.address},seller_profile:profile,buyer_snapshot:{name:"Synthetic Buyer",trn:"199000000200003"},draft:{source_id:"invoice",currency:"AED",customer:{id:"0235:1990000002",name:"Synthetic Buyer",vat_number:"199000000200003"}}}};
const review={draft_id:"draft",evidence_sha256:"fingerprint",send_enabled:false};
test("local evidence, reviewed fingerprint, archived parties and amounts are required",()=>{
 assert.equal(checkLocalArchive(saved,review,company,profile).participant,"0235:1990000002");
 assert.equal(checkLocalArchive(saved,null,company,profile).reason,"local_review_required");
 assert.equal(checkLocalArchive(saved,{...review,evidence_sha256:"other"},company,profile).reason,"local_review_required");
 assert.equal(checkLocalArchive(saved,review,{...company,legal_name:"Other"},profile).reason,"seller_details_changed");
 assert.equal(checkLocalArchive({...saved,evidence:{...saved.evidence,total_fils:1}},review,company,profile).reason,"financial_review");
});
