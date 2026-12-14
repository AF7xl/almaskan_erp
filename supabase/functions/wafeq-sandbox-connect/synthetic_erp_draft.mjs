import {guideErpInvoice} from "./erp_invoice_preview.mjs";
export function syntheticErpDraft(sellerTin,runId,nowMs){
  if(!/^1[0-9]{9}$/.test(sellerTin)||!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(runId)||!Number.isFinite(nowMs))throw Error("Invalid test context");
  const buyerTin=sellerTin==="1999200000"?"1999200001":"1999200000";
  const buyer={id:"00000000-0000-4000-8000-000000000001",name:"Synthetic ERP Guide Buyer",address:"Synthetic Test Street, Dubai, UAE",trn:buyerTin+"00003",customer_type:"company"};
  const seller={legal_name:"Synthetic ERP Guide Seller",trn:sellerTin+"00003",address:"Synthetic Test Street, Sharjah, UAE"};
  const day=new Date(nowMs+14400000).toISOString().slice(0,10),due=new Date(nowMs+14400000+30*86400000).toISOString().slice(0,10);
  const row={id:runId,company_id:1,project_id:"00000000-0000-4000-8000-000000000002",quote_id:null,family_id:runId,status:"issued",kind:"tax_invoice",billing_mode:"tax_percent",invoice_number:"ERP-GUIDE-"+runId,subject:"Synthetic gypsum service",issued_at:new Date(nowMs).toISOString(),supply_date:day,installment_percent:100,taxable_base_fils:123457,net_fils:123457,vat_fils:6173,total_fils:129630,prior_net_fils:0,company_snapshot:seller,customer_snapshot:buyer,lines:[{description:"Synthetic gypsum service",charge_fils:123457,line_vat_fils:6173}]};
  const context={manualCandidates:[],manualCandidatesComplete:true,currentBuyer:buyer,buyerProfile:{tin:buyerTin,street:"Test Street 1",city:"Dubai",emirate:"DXB",licence_number:"TEST-10001",licence_authority:"Dubai Economy and Tourism"},sellerProfile:{tin:sellerTin,street:"Test Street 2",city:"Sharjah",emirate:"SHJ"}};
  const result=guideErpInvoice(row,context,{stage:"standalone",due_date:due,prior_ids:[],details_confirmed:true,history_confirmed:true,scope_confirmed:true});
  if(result.draft_status!=="draft_prepared"||result.send_enabled!==false)throw Error("Synthetic guide failed");
  return {payload:result.draft,net_fils:result.net_fils,vat_fils:result.vat_fils,total_fils:result.total_fils};
}
