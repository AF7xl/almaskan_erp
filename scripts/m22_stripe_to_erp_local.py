"""Stripe test-only payment bridge to disposable local Supabase.

Never pass hosted credentials or use this with a customer database.
The worker re-retrieves canonical provider evidence and writes via a fixed
operator-only SQL function, never through a client-accessible payment RPC.
"""
import argparse
from contextlib import closing
from datetime import datetime
import json
import os
import sqlite3
import subprocess
from urllib.parse import urlparse
from zoneinfo import ZoneInfo

from m22_stripe_sandbox import (AMOUNT,API_VERSION,bound_subscription,
    check_customer,identifier,invoice_evidence,invoice_intent_id,provider_client,test_key,validate_price)

def local_stack(config):
    parsed=urlparse(config["API_URL"])
    if (parsed.scheme,parsed.hostname,parsed.port) not in (
        ("http","127.0.0.1",54321),("http","localhost",54321)
    ) or parsed.username or parsed.password or parsed.path not in ("","/") or parsed.query or parsed.fragment:
        raise ValueError("Disposable local Supabase required")
    # No DB URL, container name, SQL host or production credentials accepted.
    return ["docker","exec","-i","supabase_db_almaskan_erp_local","psql",
            "-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1"]

def canonical_payment(stripe,invoice_id,customer,subscription,price,expected_amount=AMOUNT):
    if type(expected_amount) is not int or expected_amount not in (39900,44900):
        raise ValueError('Unapproved plan amount')
    invoice_id=identifier(invoice_id,"in_")
    customer=identifier(customer,"cus_")
    subscription=identifier(subscription,"sub_")
    price=identifier(price,"price_")
    check_customer(stripe.Customer.retrieve(customer),customer)
    validate_price(stripe.Price.retrieve(price),price,expected_amount)
    bound_subscription(stripe,customer,subscription,price)
    invoice=stripe.Invoice.retrieve(invoice_id)
    evidence=invoice_evidence(invoice,customer,subscription,price,expected_amount)
    if evidence["invoice"]!=invoice_id or invoice.get("collection_method")!="charge_automatically" or invoice.get("billing_reason") not in ("subscription_create","subscription_cycle"):
        raise ValueError("Unsupported invoice")
    intent_id=invoice_intent_id(stripe,invoice,expected_amount)
    intent=stripe.PaymentIntent.retrieve(intent_id)
    if (intent.get("id")!=intent_id or intent.get("livemode") is not False
        or intent.get("customer")!=customer or intent.get("currency")!="aed"
        or intent.get("status")!="succeeded" or type(intent.get("amount_received")) is not int
        or intent["amount_received"]!=expected_amount):
        raise ValueError("Payment intent mismatch")
    charge_id=identifier(intent.get("latest_charge"),"ch_")
    charge=stripe.Charge.retrieve(charge_id)
    if (charge.get("id")!=charge_id or charge.get("livemode") is not False
        or charge.get("customer")!=customer or charge.get("payment_intent")!=intent_id
        or charge.get("paid") is not True or charge.get("captured") is not True
        or charge.get("disputed") is not False or charge.get("refunded") is not False
        or charge.get("currency")!="aed" or type(charge.get("amount_captured")) is not int
        or charge["amount_captured"]!=expected_amount or type(charge.get("amount_refunded")) is not int
        or charge["amount_refunded"]!=0):
        raise ValueError("Charge requires payment review")
    zone=ZoneInfo("Asia/Dubai")
    start=datetime.fromtimestamp(evidence["period_start"],zone).date().isoformat()
    end=datetime.fromtimestamp(evidence["period_end"],zone).date().isoformat()
    result={"invoice":invoice_id,"customer":customer,"subscription":subscription,
        "price":price,"charge":charge_id,"start":start,"end":end}
    if expected_amount!=AMOUNT:
        result["amount_fils"]=expected_amount
    return result

def post_local(config,event_id,evidence):
    args=local_stack(config)
    amount=evidence.get("amount_fils",AMOUNT)
    if type(amount) is not int or amount not in (39900,44900):
        raise ValueError("Unapproved plan amount")
    params=dict(evidence,event=identifier(event_id,"evt_"),amount_fils=amount)
    for name,value in params.items():
        args.extend(["-v",f"{name}={value}"])
    query="""select erp_private.apply_stripe_test_invoice(
       :'event',:'invoice',:'customer',:'subscription',:'price',:'charge',
       :'amount_fils'::bigint,'aed',:'start'::date,:'end'::date,false);"""
    result=subprocess.run(args,input=query,text=True,capture_output=True,timeout=30)
    if result.returncode or result.stdout.strip() not in ("posted","duplicate"):
        raise ValueError("Posting requires operator review")
    return result.stdout.strip()

def reconcile_inbox(stripe,conn,config,customer,subscription,price):
    local_stack(config)
    # Only previously SDK-verified success events are eligible. The local
    # inbox is operator-trusted, not a signed third-party authorization store.
    # Re-fetch canonical provider evidence on every attempt. Other events
    # are retained for review and cannot create paid periods.
    events=conn.execute("""select id,invoice from events
        where kind='invoice.payment_succeeded' and decision='review_payment'
        order by rowid""").fetchall()
    result={"posted":0,"duplicate":0,"review":0}
    for event,invoice in events:
        try:
            evidence=canonical_payment(stripe,invoice,customer,subscription,price)
            state=post_local(config,event,evidence)
            result[state]+=1
        except Exception:
            result["review"]+=1
    return result

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--local-status",required=True,help="Disposable Supabase status JSON")
    parser.add_argument("--inbox",required=True,help="Owner-private sandbox receipt inbox")
    args=parser.parse_args()
    with open(args.local_status,encoding="utf-8") as f:
        cfg=json.load(f)
    local_stack(cfg)
    import stripe
    stripe=provider_client(stripe,test_key(os.environ.get("STRIPE_TEST_SECRET_KEY")))
    customer=identifier(os.environ.get("STRIPE_TEST_CUSTOMER_ID"),"cus_")
    subscription=identifier(os.environ.get("STRIPE_TEST_SUBSCRIPTION_ID"),"sub_")
    price=identifier(os.environ.get("STRIPE_TEST_PRICE_ID"),"price_")
    from pathlib import Path
    path=Path(args.inbox).expanduser().resolve(strict=True)
    if os.name!="nt" and path.stat().st_mode & 0o077:
        raise ValueError("Inbox must be owner-private")
    with closing(sqlite3.connect(path.as_uri()+"?mode=ro",uri=True)) as conn:
        print(json.dumps(reconcile_inbox(stripe,conn,cfg,customer,subscription,price)))

if __name__=="__main__":
    try:
        main()
    except Exception:
        raise SystemExit("Sandbox bridge refused or failed; review locally. No hosted payments attempted.")
