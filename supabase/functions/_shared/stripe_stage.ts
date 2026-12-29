// Sandbox only: exact staging project, restricted key, approved prices.
import Stripe from "npm:stripe@23.2.0";
import { createClient } from "npm:@supabase/supabase-js@2.89.0";
export const origin="https://infitbooks-staging.pages.dev";
export const cors={"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Headers":"authorization,apikey,content-type,x-client-info","Access-Control-Allow-Methods":"POST,OPTIONS","Cache-Control":"no-store"};
export const json=(value:unknown,status=200)=>Response.json(value,{status,headers:cors});
export function config(){
  const url=Deno.env.get("SUPABASE_URL")??"";
  const key=Deno.env.get("STRIPE_STAGING_RESTRICTED_KEY")??"";
  const service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")??"";
  const secret=Deno.env.get("STRIPE_STAGING_WEBHOOK_SECRET")??"";
  const standard=Deno.env.get("STRIPE_STAGING_STANDARD_PRICE")??"";
  const complete=Deno.env.get("STRIPE_STAGING_COMPLETE_PRICE")??"";
  if(url!=="https://njzotqunubczpvhzmysb.supabase.co"||Deno.env.get("INFIT_STRIPE_STAGING_ENABLED")!=="true"||
    !key.startsWith("rk_test_")||!service||!secret.startsWith("whsec_")||
    !/^price_[A-Za-z0-9]+$/.test(standard)||!/^price_[A-Za-z0-9]+$/.test(complete)||standard===complete)throw Error("Disabled");
  const stripe=new Stripe(key,{apiVersion:"2026-11-18.endive"});
  const db=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const command=async(action:string,data:Record<string,unknown>)=>{
    const {data:result,error}=await db.rpc("erp_stage_stripe_command",{p_action:action,p_data:data});
    if(error)throw Error("Database rejected request");
    return result;
  };
  return {stripe,db,secret,standard,complete,command};
}
export const id=(value:unknown):string=>typeof value==="string"?value:typeof value==="object"&&value!==null&&"id" in value?String(value.id):"";
