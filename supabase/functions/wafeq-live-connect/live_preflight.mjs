const object=v=>v!==null&&typeof v==="object"&&!Array.isArray(v)?v:null;
const nonempty=v=>typeof v==="string"&&v.trim().length>0;
const same=(a,b)=>nonempty(a)&&nonempty(b)&&a.trim()===b.trim();
export function compareRegisteredSeller(raw,company,profile){
  const outer=object(raw);
  const r=object(outer?.profile)??outer;
  if(!r||!nonempty(r.legal_name)||!nonempty(r.vat_number))return "unconfirmed";
  if(!same(r.legal_name,company?.legal_name)||!same(r.vat_number,company?.trn))return "mismatch";
  const address=object(r.address);
  if(!address||!nonempty(address.street)||!nonempty(address.city)||!nonempty(address.country)||!nonempty(address.country_subentity))return "unconfirmed";
  return same(address.street,profile?.street)&&same(address.city,profile?.city)&&address.country==="AE"&&address.country_subentity===profile?.emirate?"matched":"mismatch";
}
export function readReachability(raw,participant){
  const r=object(raw);
  if(!r||r.error!=null||typeof r.reachable!=="boolean"||(r.participant_id!=null&&r.participant_id!==participant))return "unknown";
  return r.reachable?"reachable":"not_reachable";
}
// A local archived invoice is not a provider-validated document.
export function checkLocalArchive(saved,review,company,profile){
  const e=object(saved?.evidence),draft=object(e?.draft),buyer=object(draft?.customer),snapshot=object(e?.seller_snapshot),sp=object(e?.seller_profile);
  if(!e||!draft||!buyer||!snapshot||!sp||e.draft_status!=="draft_prepared"||e.send_enabled!==false||draft.source_id!==saved.invoice_id||draft.currency!=="AED")return {reason:"invalid_archive"};
  if(!review||review.draft_id!==saved.id||review.evidence_sha256!==saved.content_sha256||review.send_enabled!==false)return {reason:"local_review_required"};
  if(!same(snapshot.name,company?.legal_name)||!same(snapshot.trn,company?.trn)||!same(snapshot.address,company?.address)||!same(sp.street,profile?.street)||!same(sp.city,profile?.city)||sp.emirate!==profile?.emirate)return {reason:"seller_details_changed"};
  if(!/^1[0-9]{12}03$/.test(buyer.vat_number??"")||buyer.id!=="0235:"+buyer.vat_number.slice(0,10)||buyer.vat_number===company?.trn||!same(buyer.name,e.buyer_snapshot?.name)||!same(buyer.vat_number,e.buyer_snapshot?.trn))return {reason:"buyer_identity_review"};
  if(![e.net_fils,e.vat_fils,e.total_fils].every(Number.isSafeInteger)||e.net_fils<=0||e.vat_fils!==Math.round(e.net_fils/20)||e.total_fils!==e.net_fils+e.vat_fils)return {reason:"financial_review"};
  return {participant:buyer.id};
}
