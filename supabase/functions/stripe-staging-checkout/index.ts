import {config,cors,json,origin} from "../_shared/stripe_stage.ts";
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
