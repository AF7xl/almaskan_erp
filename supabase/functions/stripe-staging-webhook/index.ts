import Stripe from "npm:stripe@23.2.0";
import {config,id,json} from "../_shared/stripe_stage.ts";
const day=(seconds:number)=>new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Dubai",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date(seconds*1000));
// Treat snapshot event data as identifiers only; retrieve canonical Stripe objects.
Deno.serve(async req=>{
  if(req.method!=="POST")return json({error:"Method not allowed"},405);
  let conf:ReturnType<typeof config>;
  try{conf=config();}catch{return json({error:"Disabled"},503);}
  const {stripe,secret,command}=conf;
  let event:Stripe.Event;
  try{
    const sig=req.headers.get("stripe-signature")??"";
    event=await stripe.webhooks.constructEventAsync(await req.text(),sig,secret,300,Stripe.createSubtleCryptoProvider());
    if(event.livemode!==false)throw Error("Live event refused");
  }catch{return json({error:"Invalid signature or mode"},400);}
  try{
    // SDK resource shapes can evolve; the following explicit field checks
    // reject unsupported versions rather than guessing from metadata.
    const obj=event.data.object as unknown as Record<string,any>;
    const kind=event.type;
    let invoiceId="",subId="",customerId="";
    if(kind==="checkout.session.completed"||kind==="checkout.session.async_payment_succeeded"){
      const session=await stripe.checkout.sessions.retrieve(String(obj.id));
      if(session.livemode||session.payment_status!=="paid")return json({status:"awaiting paid invoice"});
      const sub=await stripe.subscriptions.retrieve(id(session.subscription));
      invoiceId=id(sub.latest_invoice);
    }else if(kind==="invoice.paid"||kind==="invoice.payment_succeeded"){
      invoiceId=String(obj.id);
    }
    if(invoiceId){
      const invoice:any=await stripe.invoices.retrieve(invoiceId);
      subId=id(invoice.parent?.subscription_details?.subscription);
      customerId=id(invoice.customer);
      if(invoice.livemode!==false||invoice.status!=="paid"||invoice.currency!=="aed"||invoice.amount_remaining!==0||!subId||!customerId)throw Error("Unverified invoice");
      const sessions=await stripe.checkout.sessions.list({subscription:subId,limit:2});
      if(sessions.data.length!==1||sessions.has_more)throw Error("Ambiguous checkout");
      const session=sessions.data[0];
      const a=await command("lookup",{session:session.id});
      if(!a)return json({status:"unrelated"});
      const sub=await stripe.subscriptions.retrieve(subId);
      if(session.livemode||session.client_reference_id!==a.attempt||session.mode!=="subscription"||
         id(session.customer)!==customerId||id(sub.customer)!==customerId||sub.livemode||!["active","trialing"].includes(sub.status)||
         sub.items.has_more||sub.items.data.length!==1||sub.items.data[0].price.id!==a.price_id||sub.items.data[0].quantity!==1||
         invoice.amount_paid!==a.amount_fils||invoice.total!==a.amount_fils||invoice.lines.has_more||invoice.lines.data.length!==1)throw Error("Invoice mismatch");
      const line=invoice.lines.data[0];
      if(line.pricing?.price_details?.price!==a.price_id||line.amount!==a.amount_fils||line.quantity!==1)throw Error("Line mismatch");
      const payments=await stripe.invoicePayments.list({invoice:invoiceId,status:"paid",limit:2});
      if(payments.has_more||payments.data.length!==1||payments.data[0].amount_paid!==a.amount_fils)throw Error("Payment mismatch");
      const pi=await stripe.paymentIntents.retrieve(id(payments.data[0].payment.payment_intent));
      const charge=await stripe.charges.retrieve(id(pi.latest_charge));
      if(pi.livemode||pi.status!=="succeeded"||pi.currency!=="aed"||pi.amount_received!==a.amount_fils||
         charge.livemode||!charge.paid||charge.refunded||charge.amount_refunded!==0||charge.disputed||
         charge.amount!==a.amount_fils||charge.currency!=="aed"||id(charge.customer)!==customerId)throw Error("Charge mismatch");
      await command("payment",{attempt:a.attempt,event:event.id,object:invoiceId,session:session.id,customer:customerId,subscription:subId,
        price:a.price_id,charge:charge.id,amount:invoice.amount_paid,currency:invoice.currency,livemode:false,start:day(line.period.start),end:day(line.period.end)});
      return json({status:"verified"});
    }
    let reason="payment_mismatch";
    if(kind==="invoice.payment_failed"||kind==="invoice.voided"||kind==="invoice.payment_action_required"){
      const inv:any=await stripe.invoices.retrieve(String(obj.id));subId=id(inv.parent?.subscription_details?.subscription);customerId=id(inv.customer);
    }else if(kind.startsWith("customer.subscription.")){
      const sub=await stripe.subscriptions.retrieve(String(obj.id));
      subId=sub.id;customerId=id(sub.customer);
      if(sub.livemode)throw Error("Live subscription refused");
      if(["active","trialing"].includes(sub.status)&&kind!=="customer.subscription.deleted"&&kind!=="customer.subscription.paused"){
        if(!sub.cancel_at_period_end)return json({status:"observed"});
        // Scheduled cancellation does not revoke the already paid entitlement.
        const a=await command("lookup",{subscription:subId,customer:customerId});
        if(a&&a.subscription_id===subId&&a.customer_id===customerId&&!sub.items.has_more&&sub.items.data.length===1&&sub.items.data[0].price.id===a.price_id&&sub.items.data[0].quantity===1)return json({status:"cancellation scheduled"});
      }
      if(sub.status==="canceled"&&sub.cancellation_details?.reason==="cancellation_requested"&&sub.ended_at&&sub.items.data.length===1&&!sub.items.has_more&&sub.ended_at>=sub.items.data[0].current_period_end){
        const a=await command("lookup",{subscription:subId,customer:customerId});
        if(a&&a.subscription_id===subId&&a.customer_id===customerId&&sub.items.data[0].price.id===a.price_id&&sub.items.data[0].quantity===1)return json({status:"period ended"});
      }
    }else if(kind==="charge.refunded"||kind==="charge.dispute.created"||kind==="radar.early_fraud_warning.created"){
      const charge=await stripe.charges.retrieve(kind==="charge.refunded"?String(obj.id):id(obj.charge));
      customerId=id(charge.customer);
      reason=kind==="charge.refunded"?"refund_review":"dispute_review";
    }else if(kind==="checkout.session.async_payment_failed"){
      const session=await stripe.checkout.sessions.retrieve(String(obj.id));subId=id(session.subscription);customerId=id(session.customer);
    }else return json({status:"ignored"});
    let a=await command("lookup",{subscription:subId,customer:customerId});
    if(!a&&subId){
      const sessions=await stripe.checkout.sessions.list({subscription:subId,limit:2});
      if(sessions.data.length===1&&!sessions.has_more)a=await command("lookup",{session:sessions.data[0].id});
    }
    if(!a)return json({status:"unrelated"});
    await command("hold",{attempt:a.attempt,event:event.id,object:String(obj.id),reason});
    return json({status:"review"});
  }catch(_){return json({error:"Event requires retry or operator reconciliation"},503);}
});
