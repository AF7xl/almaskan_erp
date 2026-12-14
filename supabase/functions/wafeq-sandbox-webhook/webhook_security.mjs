const encoder=new TextEncoder();
export const eventId=v=>typeof v==="string"&&/^evt_[A-Za-z0-9_-]{1,160}$/.test(v);
const b64=v=>{
  if(typeof v!=="string"||!/^[A-Za-z0-9+/]+={0,2}$/.test(v)||v.length>1024)return null;
  try{const raw=atob(v);if(btoa(raw).replace(/=+$/,"")!==v.replace(/=+$/,""))return null;return Uint8Array.from(raw,c=>c.charCodeAt(0));}catch{return null;}
};
export async function verifyWebhook(raw,headers,secrets,nowSeconds=Math.floor(Date.now()/1000)){
  const id=headers.get("webhook-id"),ts=headers.get("webhook-timestamp"),sig=headers.get("webhook-signature");
  if(!eventId(id)||typeof ts!=="string"||!/^[0-9]{10}$/.test(ts)||Math.abs(nowSeconds-Number(ts))>300||typeof sig!=="string"||sig.length>4096)return false;
  const signatures=sig.split(/\s+/).filter(x=>x.startsWith("v1,")).map(x=>b64(x.slice(3))).filter(x=>x?.length===32);
  if(!signatures.length||signatures.length>8)return false;
  const prefix=encoder.encode(id+"."+ts+".");
  const message=new Uint8Array(prefix.length+raw.length);message.set(prefix);message.set(raw,prefix.length);
  for(const secret of secrets){
    if(typeof secret!=="string"||!secret.startsWith("whsec_"))continue;
    const bytes=b64(secret.slice(6));if(!bytes||bytes.length<16)continue;
    const key=await crypto.subtle.importKey("raw",bytes,{name:"HMAC",hash:"SHA-256"},false,["verify"]);
    for(const value of signatures)if(await crypto.subtle.verify("HMAC",key,value,message))return true;
  }
  return false;
}
const object=v=>v!==null&&typeof v==="object"&&!Array.isArray(v)?v:null;
const statuses=["queued","sending","retrying","sent","received_by_ap","forwarded","delivered_confirmed","rejected","failed","attention_required","not_applicable","delivered","REPORTED","NOT_COMPLIANT","FAILED","WITHDRAWN"];
export function parseSandboxEvent(raw,id){
  const event=object(raw);
  if(!event||!eventId(id)||event.id!==id||event.environment!=="sandbox"||event.version!=="1"||typeof event.test!=="boolean"||typeof event.created_at!=="string"||!Number.isFinite(Date.parse(event.created_at)))return null;
  if(!["document.sent","document.status","document.reported"].includes(event.type))return {ignored:true};
  const d=object(event.data);if(!d)return null;
  const hint=event.type==="document.sent"?d.status:event.type==="document.status"?d.delivery_status:d.tax_authority_status;
  const fields={event_id:id,event_type:event.type,created_at:new Date(event.created_at).toISOString(),is_test:event.test,status_hint:statuses.includes(hint)?hint:null};
  if(event.test)return {fields};
  if(event.type==="document.reported")return {ignored:true};
  const idOk=typeof d.document_id==="string"&&/^inv_[A-Za-z0-9_-]{1,100}$/.test(d.document_id);
  const sourceOk=typeof d.source_id==="string"&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(d.source_id);
  if((d.document_id!=null&&!idOk)||(d.source_id!=null&&!sourceOk)||(!idOk&&!sourceOk))return {ignored:true};
  if(typeof d.taxpayer_id!=="string"||!/^txpay_[A-Za-z0-9_-]{1,100}$/.test(d.taxpayer_id)||!Array.isArray(d.grant_ids)||!d.grant_ids.length||d.grant_ids.length>50||!d.grant_ids.every(x=>typeof x==="string"&&/^tgr_[A-Za-z0-9_-]{1,100}$/.test(x))||typeof event.participant_id!=="string"||!/^0235:\d{10}$/.test(event.participant_id))return {ignored:true};
  return {fields,document_id:idOk?d.document_id:null,source_id:sourceOk?d.source_id:null,taxpayer_id:d.taxpayer_id,grant_ids:d.grant_ids,participant_id:event.participant_id,invoice_number:typeof d.invoice_number==="string"?d.invoice_number:null};
}
