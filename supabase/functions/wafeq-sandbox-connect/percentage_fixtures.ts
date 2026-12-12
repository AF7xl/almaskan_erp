import { mapPercentageInvoice } from "./percentage_mapper.mjs";

// Only generated test records: never accept ERP data or client-provided payloads.
export function percentageFixtures(sellerTin:string,runId:string,nowMs:number){
  if(!/^1[0-9]{9}$/.test(sellerTin)||!/^[a-f0-9-]{36}$/.test(runId))throw new Error("invalid synthetic fixture context");
  const buyerTin=sellerTin==="1999200000"?"1999200001":"1999200000";
  const day=new Date(nowMs+4*3600000).toISOString().slice(0,10);
  const due=new Date(nowMs+4*3600000+30*86400000).toISOString().slice(0,10);
  const seller={legal_name:"Synthetic Fixture Seller",trn:sellerTin+"00003"};
  const buyer={name:"Synthetic ERP Test Buyer",trn:buyerTin+"00003"};
  // Seller fields below are deliberately fictional local fixtures, not an
  // assertion that the provider's registered legal name has been verified.
  const ctx={scope:"uae_standard_rated_service",scopeConfirmed:true,historyConfirmed:true,identityConfirmed:true,registeredSellerName:seller.legal_name,registeredSellerTrn:seller.trn,registeredSellerTin:sellerTin,buyerProfile:{confirmedName:buyer.name,confirmedTrn:buyer.trn,street:"Test Street 1",city:"Dubai",emirate:"DXB",licence_number:"TEST-10001",licence_authority:"Dubai Economy and Tourism"},issueDate:day,dueDate:due};
  const prior:{invoice_number:string;issue_date:string;net_fils:number;verified:boolean;sameSupply:boolean;taxCategory:string}[]=[];
  return (["advance","progress","final"] as const).map((stage,i)=>{
    const pct=[30,40,30][i],net=pct*10000,vat=net/20;
    const number="ERP-MAP-"+stage.toUpperCase()+"-"+runId;
    const row={id:number,invoice_number:number,status:"issued",kind:"tax_invoice",billing_mode:"tax_percent",issued_at:new Date(nowMs).toISOString(),supply_date:day,subject:"Synthetic gypsum "+stage,installment_percent:pct,taxable_base_fils:1000000,net_fils:net,vat_fils:vat,total_fils:net+vat,company_snapshot:seller,customer_snapshot:buyer,lines:[{description:"Synthetic contract allocation",charge_fils:net,line_vat_fils:vat}]};
    const mapped=mapPercentageInvoice(row,{...ctx,stage,precedingInvoices:[...prior]});
    prior.push({invoice_number:number,issue_date:day,net_fils:net,verified:true,sameSupply:true,taxCategory:"S"});
    return {stage,number,mapped};
  });
}
