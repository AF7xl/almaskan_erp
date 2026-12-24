import {config,cors,json,origin,id} from "../_shared/stripe_stage.ts";
Deno.serve(async req=>{
  if(req.headers.get("origin")!==origin)return json({error:"Forbidden"},403);
  if(req.method==="OPTIONS")return new Response(null,{headers:cors});
  if(req.method!=="POST")return json({error:"Method not allowed"},405);
  try{
    const {stripe,db,standard,complete,command}=config();
    const auth=req.headers.get("authorization")??"";
    if(!auth.startsWith("Bearer "))return json({error:"Authentication required"},401);
    const {data:{user},error}=await db.auth.getUser(auth.slice(7));
    if(error||!user||!user.email_confirmed_at||user.is_anonymous)return json({error:"Verified account required"},401);
    const body=await req.json();
    if(["subscription_status","cancel_plan","resume_plan"].includes(body?.action)){
      if(!Number.isSafeInteger(body.company_id)||body.company_id<=0)return json({error:"Invalid company"},400);
      const {data:a,error:lookupError}=await db.rpc("erp_stage_stripe_manage",{p_user:user.id,p_company:body.company_id});
      if(lookupError)throw Error("Billing lookup unavailable");
      if(!a)return json({managed:false});
      let sub=await stripe.subscriptions.retrieve(a.subscription_id);
      const matches=()=>sub.livemode===false&&sub.id===a.subscription_id&&id(sub.customer)===a.customer_id&&
        !sub.items.has_more&&sub.items.data.length===1&&sub.items.data[0].price.id===a.price_id&&sub.items.data[0].quantity===1;
      if(!matches())throw Error("Subscription mismatch");
      if(body.action!=="subscription_status"){
        if(body.confirmed!==true||sub.status!=="active"||sub.schedule||sub.cancel_at&&!sub.cancel_at_period_end)throw Error("Subscription requires review");
        const cancel=body.action==="cancel_plan";
        if(sub.cancel_at_period_end!==cancel){
          // No immediate cancellation, refunds, proration or new checkout.
          sub=await stripe.subscriptions.update(sub.id,{cancel_at_period_end:cancel});
        }
        if(!matches()||sub.cancel_at_period_end!==cancel)throw Error("Change not verified");
      }
      const item=sub.items.data[0];
      return json({managed:true,status:sub.status,cancel_at_period_end:sub.cancel_at_period_end,period_end:item.current_period_end});
    }
    const plan=body?.plan;
    if(plan!=="standard"&&plan!=="complete")return json({error:"Invalid plan"},400);
    const price=plan==="standard"?standard:complete;
    const catalog=await stripe.prices.retrieve(price);
    if(catalog.livemode||!catalog.active||catalog.currency!=="aed"||catalog.unit_amount!==(plan==="standard"?39900:44900)||
       catalog.recurring?.interval!=="month"||catalog.recurring.interval_count!==1)throw Error("Catalog mismatch");
    const a=await command("prepare",{user:user.id,plan,price});
    const session=a.session_id?await stripe.checkout.sessions.retrieve(a.session_id):await stripe.checkout.sessions.create({
      mode:"subscription",line_items:[{price,quantity:1}],customer_email:user.email,
      client_reference_id:a.attempt,
      integration_identifier:"infitbooks-staging-kqjzmxpw",
      success_url:origin+"/?billing=return",cancel_url:origin+"/?billing=cancel",
      automatic_tax:{enabled:false}
    },{idempotencyKey:"infit-stage-"+a.attempt});
    if(session.livemode||session.mode!=="subscription"||session.client_reference_id!==a.attempt||session.status!=="open"||!session.url)throw Error("Existing checkout requires reconciliation");
    await command("session",{attempt:a.attempt,session:session.id});
    return json({url:session.url});
  }catch(_){return json({error:"Checkout unavailable or existing attempt requires review"},409);}
});
