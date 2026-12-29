// Never log URLs, headers, query filters, response messages, JWTs, OAuth
// credentials or invoice data. Only internal stage names and bounded codes.
const schemaCodes=new Set(["42P01","42703","42883","PGRST202","PGRST204","PGRST205"]);
const allowedCodes=new Set([...schemaCodes,"42501","PGRST000","PGRST001","PGRST002","PGRST301","PGRST302","PGRST303"]);

export class SandboxBackendFailure extends Error{
  constructor(stage,reason,http=null,code=null){
    super("Sandbox backend unavailable");
    // Stage is constructed solely from constant internal endpoints.
    this.stage=/^(auth_user|server_config|rest_erp_[a-z_]+)$/.test(stage)?stage:"internal";
    this.reason=["network","timeout","http","invalid_response","missing_config"].includes(reason)?reason:"internal";
    this.http=Number.isInteger(http)&&http>=100&&http<=599?http:null;
    this.code=allowedCodes.has(code)?code:null;
  }
}
export async function backendFetch(stage,url,options,fetcher=fetch){
  try{return await fetcher(url,options);}
  catch(e){throw new SandboxBackendFailure(stage,e?.name==="TimeoutError"||e?.name==="AbortError"?"timeout":"network");}
}
export async function backendJson(stage,response){
  if(!response.ok){
    let code=null;
    try{code=(await response.json())?.code;}catch{/* No raw body is retained. */}
    throw new SandboxBackendFailure(stage,"http",response.status,code);
  }
  try{return await response.json();}
  catch{throw new SandboxBackendFailure(stage,"invalid_response",response.status);}
}
export function diagnostic(error){
  if(!(error instanceof SandboxBackendFailure))return {stage:"internal",reason:"internal",http:null,code:null,public_code:"SANDBOX_BACKEND_UNAVAILABLE"};
  let public_code="SANDBOX_BACKEND_UNAVAILABLE";
  if(error.reason==="missing_config")public_code="SANDBOX_SERVER_CONFIG";
  else if(schemaCodes.has(error.code))public_code="SANDBOX_SCHEMA_UNAVAILABLE";
  return {stage:error.stage,reason:error.reason,http:error.http,code:error.code,public_code};
}
