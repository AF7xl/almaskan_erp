"""Operator-only Stripe sandbox harness. Never accepts real money. Optional local ERP bridge for disposable fixtures only.

Use a dedicated Stripe test account/customer/price. The local SQLite inbox
contains synthetic identifiers only. It is not a production payment ledger.
"""
import argparse
from contextlib import closing
import json
import os
import re
import sqlite3
import time
import uuid
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from urllib.parse import urlparse

AMOUNT=39900
API_VERSION="2026-11-18.endive"
MAX_BODY=256*1024
REVIEW_TYPES={"invoice.payment_failed","invoice.voided","customer.subscription.deleted",
              "customer.subscription.updated","charge.refunded","charge.dispute.created"}

def identifier(value,prefix):
    if not isinstance(value,str) or not re.fullmatch(re.escape(prefix)+r"[A-Za-z0-9]{1,120}",value):
        raise ValueError("Invalid sandbox identifier")
    return value

def request_key(value):
    return str(uuid.UUID(value))

def test_key(key):
    if not isinstance(key,str) or not key.startswith(("sk_test_","rk_test_")):
        raise ValueError("A dedicated Stripe test secret key is required")
    return key

def local_redirect(value):
    p=urlparse(value)
    if p.scheme!="http" or p.hostname not in ("127.0.0.1","localhost") or p.username or p.password or p.fragment or p.port!=8765:
        raise ValueError("Use the fixed loopback sandbox redirect")
    return value

def validate_price(price,expected,expected_amount=AMOUNT):
    if type(expected_amount) is not int or expected_amount not in (39900,44900):
        raise ValueError("Unapproved plan amount")
    if (price.get("id")!=expected or price.get("livemode") is not False
        or price.get("active") is not True or price.get("currency")!="aed"
        or type(price.get("unit_amount")) is not int or price["unit_amount"]!=expected_amount
        or price.get("type")!="recurring" or price.get("billing_scheme")!="per_unit"):
        raise ValueError("Unexpected sandbox price")
    recurring=price.get("recurring") or {}
    if recurring.get("interval")!="month" or recurring.get("interval_count")!=1 or recurring.get("usage_type")!="licensed":
        raise ValueError("Expected one licensed monthly recurring price")

def check_customer(customer,expected):
    if customer.get("id")!=expected or customer.get("livemode") is not False or customer.get("deleted"):
        raise ValueError("Unexpected sandbox customer")

def plain_object(value):
    """Stripe 17 resources are not iterable mappings; normalize at the SDK boundary."""
    if isinstance(value,dict):
        return {k:plain_object(v) for k,v in value.items()}
    if isinstance(value,list):
        return [plain_object(v) for v in value]
    convert=getattr(value,"to_dict",None)
    if callable(convert):
        return plain_object(convert())
    legacy=getattr(value,"to_dict_recursive",None)
    if callable(legacy):
        return plain_object(legacy())
    return value

def provider_client(sdk,key):
    """Use the instance-scoped current SDK; no global API configuration."""
    from types import SimpleNamespace
    client=sdk.StripeClient(test_key(key),stripe_version=API_VERSION)
    def resource(service):
        return SimpleNamespace(
            retrieve=lambda id:plain_object(service.retrieve(id)),
            list=lambda **kw:plain_object(service.list(kw)),
            create=lambda **kw:write(service.create,kw),
            modify=lambda id,**kw:write(service.update,kw,id))
    def write(method,params,*args):
        idem=params.pop("idempotency_key",None)
        return plain_object(method(*args,params,options={"idempotency_key":idem} if idem else {}))
    v=client.v1
    return SimpleNamespace(Customer=resource(v.customers),Price=resource(v.prices),
        Subscription=resource(v.subscriptions),Invoice=resource(v.invoices),
        InvoicePayment=resource(v.invoice_payments),PaymentIntent=resource(v.payment_intents),
        Charge=resource(v.charges),Refund=resource(v.refunds),
        checkout=SimpleNamespace(Session=resource(v.checkout.sessions)),Webhook=sdk.Webhook)

def invoice_evidence(invoice,customer,subscription,price,expected_amount=AMOUNT):
    """Reconcile both Acacia fixtures and current parent/pricing fields."""
    if type(expected_amount) is not int or expected_amount not in (39900,44900):
        raise ValueError("Unapproved plan amount")
    parent=invoice.get("parent") or {}
    modern=parent.get("type")=="subscription_details"
    if modern:
        linked=(parent.get("subscription_details") or {}).get("subscription")
        if invoice.get("subscription") not in (None,linked):
            raise ValueError("Conflicting subscription fields")
    else:
        linked=invoice.get("subscription")
    if (invoice.get("object")!="invoice" or invoice.get("livemode") is not False
        or invoice.get("customer")!=customer or linked!=subscription
        or invoice.get("status")!="paid" or invoice.get("currency")!="aed"
        or type(invoice.get("amount_paid")) is not int or invoice["amount_paid"]!=expected_amount
        or type(invoice.get("amount_remaining")) is not int or invoice["amount_remaining"]!=0
        or (invoice.get("paid_out_of_band") is not False if not modern else invoice.get("paid_out_of_band") not in (None,False))):
        raise ValueError("Invoice failed sandbox reconciliation")
    lines=invoice.get("lines") or {}
    entries=lines.get("data")
    if lines.get("has_more") is not False or not isinstance(entries,list) or len(entries)!=1:
        raise ValueError("Expected exactly one complete invoice line")
    line=entries[0]
    period=line.get("period") or {}
    if modern:
        pricing=line.get("pricing") or {}
        lp=line.get("parent") or {}
        details=lp.get("subscription_item_details") or {}
        line_price=(pricing.get("price_details") or {}).get("price")
        proration=details.get("proration")
        if (pricing.get("type")!="price_details" or lp.get("type")!="subscription_item_details"
            or details.get("subscription")!=subscription or line.get("livemode") is not False
            or line.get("currency")!="aed" or line.get("invoice")!=invoice.get("id")):
            raise ValueError("Modern invoice line binding mismatch")
    else:
        line_price=(line.get("price") or {}).get("id")
        proration=line.get("proration")
    if (line_price!=price or type(line.get("quantity")) is not int or line["quantity"]!=1
        or proration is not False or type(line.get("amount")) is not int or line["amount"]!=expected_amount
        or type(period.get("start")) is not int or type(period.get("end")) is not int
        or period["start"]>=period["end"]):
        raise ValueError("Invoice plan or period mismatch")
    return {"invoice":identifier(invoice.get("id"),"in_"),"period_start":period["start"],"period_end":period["end"]}

def invoice_intent_id(stripe,invoice,expected_amount=AMOUNT):
    """Current invoices require a complete, exact, paid InvoicePayment."""
    if type(expected_amount) is not int or expected_amount not in (39900,44900):
        raise ValueError("Unapproved plan amount")
    if (invoice.get("parent") or {}).get("type")!="subscription_details":
        return identifier(invoice.get("payment_intent"),"pi_")
    iid=identifier(invoice.get("id"),"in_")
    payments=stripe.InvoicePayment.list(invoice=iid,limit=100)
    entries=payments.get("data")
    if payments.get("has_more") is not False or not isinstance(entries,list) or len(entries)!=1:
        raise ValueError("Invoice must have exactly one payment")
    p=entries[0]
    ref=p.get("payment") or {}
    if (p.get("object")!="invoice_payment" or p.get("livemode") is not False
        or p.get("invoice")!=iid or p.get("status")!="paid" or p.get("currency")!="aed"
        or type(p.get("amount_paid")) is not int or p["amount_paid"]!=expected_amount
        or ref.get("type")!="payment_intent"):
        raise ValueError("Invoice payment mismatch")
    intent=identifier(ref.get("payment_intent"),"pi_")
    if invoice.get("payment_intent") not in (None,intent):
        raise ValueError("Conflicting payment reference")
    return intent

def open_inbox(path):
    # Create with restrictive permissions. Keep outside Git and shared folders.
    path=Path(path).expanduser().resolve()
    path.parent.mkdir(parents=True,exist_ok=True)
    fd=os.open(path,os.O_CREAT|os.O_RDWR,0o600)
    os.close(fd)
    if os.name!="nt" and path.stat().st_mode & 0o077:
        raise ValueError("Sandbox inbox permissions must be owner-only")
    conn=sqlite3.connect(path,timeout=15)
    conn.execute("PRAGMA journal_mode=DELETE")
    conn.execute("CREATE TABLE IF NOT EXISTS events(id TEXT PRIMARY KEY, kind TEXT NOT NULL, decision TEXT NOT NULL, invoice TEXT)")
    conn.execute("CREATE TABLE IF NOT EXISTS invoice_evidence(invoice TEXT PRIMARY KEY, period_start INTEGER NOT NULL, period_end INTEGER NOT NULL)")
    conn.commit()
    return conn

def store_event(conn,event_id,kind,decision,evidence=None):
    """One transaction; duplicate event and duplicate invoice are independent keys."""
    identifier(event_id,"evt_")
    with conn:
        conn.execute("BEGIN IMMEDIATE")
        prior=conn.execute("SELECT kind,decision,invoice FROM events WHERE id=?",(event_id,)).fetchone()
        invoice=evidence["invoice"] if evidence else None
        if prior:
            if prior!=(kind,decision,invoice):
                raise ValueError("Conflicting event replay")
            return "duplicate_event"
        if evidence:
            row=conn.execute("SELECT period_start,period_end FROM invoice_evidence WHERE invoice=?",(invoice,)).fetchone()
            period=(evidence["period_start"],evidence["period_end"])
            if row and row!=period:
                raise ValueError("Conflicting invoice replay")
            conn.execute("INSERT OR IGNORE INTO invoice_evidence VALUES(?,?,?)",(invoice,*period))
        conn.execute("INSERT INTO events VALUES(?,?,?,?)",(event_id,kind,decision,invoice))
    return decision

def verify_event(stripe,body,signature,secret,now=None):
    if not isinstance(body,bytes) or len(body)>MAX_BODY or not secret.startswith("whsec_") or not signature or len(signature)>4096:
        raise ValueError("Invalid webhook envelope")
    ts=[x[2:] for x in signature.split(",") if x.startswith("t=")]
    if len(ts)!=1 or not ts[0].isdigit() or abs((time.time() if now is None else now)-int(ts[0]))>300:
        raise ValueError("Webhook timestamp outside tolerance")
    event=stripe.Webhook.construct_event(body,signature,secret,tolerance=300)
    event=plain_object(event)
    if not isinstance(event,dict):
        raise ValueError("Invalid event object")
    if event.get("livemode") is not False or event.get("object")!="event" or event.get("account"):
        raise ValueError("Only direct-account test events accepted")
    identifier(event.get("id"),"evt_")
    return event

def handle_event(stripe,conn,event,customer,subscription,price):
    kind=event.get("type")
    payload=event.get("data")
    snapshot=payload.get("object") if isinstance(payload,dict) else None
    if not isinstance(kind,str) or not isinstance(snapshot,dict):
        raise ValueError("Malformed event")
    if kind=="invoice.payment_succeeded":
        iid=identifier(snapshot.get("id"),"in_")
        if snapshot.get("customer")!=customer:
            return "ignored_other_customer"
        invoice=stripe.Invoice.retrieve(iid)
        evidence=invoice_evidence(invoice,customer,subscription,price)
        if evidence["invoice"]!=iid:
            raise ValueError("Canonical invoice ID mismatch")
        return store_event(conn,event["id"],kind,"review_payment",evidence)
    if kind in REVIEW_TYPES:
        # Refund/dispute and cancellation are review events, never auto-grants.
        if kind=="charge.dispute.created":
            charge=stripe.Charge.retrieve(identifier(snapshot.get("charge"),"ch_"))
            if charge.get("livemode") is not False or charge.get("customer")!=customer:
                return "ignored_other_customer"
        elif snapshot.get("customer")!=customer:
            return "ignored_other_customer"
        return store_event(conn,event["id"],kind,"review_exception")
    return "ignored"

def bound_subscription(stripe,customer,subscription,price):
    item=stripe.Subscription.retrieve(subscription)
    lines=item.get("items") or {}
    entries=lines.get("data")
    if (item.get("id")!=subscription or item.get("livemode") is not False
        or item.get("customer")!=customer or lines.get("has_more") is not False
        or not isinstance(entries,list) or len(entries)!=1
        or (entries[0].get("price") or {}).get("id")!=price or entries[0].get("quantity")!=1):
        raise ValueError("Unexpected sandbox subscription binding")
    return item

def checkout(stripe,customer,price,request):
    check_customer(stripe.Customer.retrieve(customer),customer)
    validate_price(stripe.Price.retrieve(price),price)
    # Dedicated fixture only. Existing open checkout or nonterminal subscription
    # must be resolved before initiating a different request.
    sessions=stripe.checkout.Session.list(customer=customer,status="open",limit=100)
    if sessions.get("has_more") or any(x.get("client_reference_id")!=request for x in sessions.get("data",[])):
        raise ValueError("Existing open Checkout requires review")
    subscriptions=stripe.Subscription.list(customer=customer,status="all",limit=100)
    if subscriptions.get("has_more") or any(x.get("status") not in ("canceled","incomplete_expired") for x in subscriptions.get("data",[])):
        raise ValueError("Existing subscription requires review")
    result=stripe.checkout.Session.create(customer=customer,mode="subscription",
        line_items=[{"price":price,"quantity":1}],client_reference_id=request,
        integration_identifier="almaskan-erp-sandbox-kqvtrnpx",allow_promotion_codes=False,
        success_url=local_redirect("http://127.0.0.1:8765/success"),
        cancel_url=local_redirect("http://127.0.0.1:8765/cancel"),
        idempotency_key="erp-sandbox-checkout-"+request)
    url=result.get("url")
    parsed=urlparse(url or "")
    if result.get("livemode") is not False or not str(result.get("id","")).startswith("cs_test_") or parsed.scheme!="https" or parsed.netloc!="checkout.stripe.com":
        raise ValueError("Unexpected Checkout response")
    return url

def refund_test(stripe,invoice,customer,subscription,price,request):
    evidence=invoice_evidence(invoice,customer,subscription,price)
    intent_id=invoice_intent_id(stripe,invoice)
    intent=stripe.PaymentIntent.retrieve(intent_id)
    if (intent.get("id")!=intent_id or intent.get("livemode") is not False
        or intent.get("customer")!=customer or intent.get("status")!="succeeded"
        or intent.get("currency")!="aed" or intent.get("amount_received")!=AMOUNT):
        raise ValueError("Payment intent mismatch")
    charge_id=identifier(intent.get("latest_charge"),"ch_")
    charge=stripe.Charge.retrieve(charge_id)
    if (charge.get("id")!=charge_id or charge.get("livemode") is not False
        or charge.get("customer")!=customer or charge.get("payment_intent")!=intent_id
        or charge.get("paid") is not True or charge.get("captured") is not True
        or charge.get("currency")!="aed" or charge.get("amount_captured")!=AMOUNT
        or type(charge.get("amount_refunded")) is not int or charge["amount_refunded"]!=0):
        raise ValueError("Refund requires unrefunded matching sandbox charge; review retries in dashboard")
    result=stripe.Refund.create(payment_intent=intent_id,amount=AMOUNT,
        idempotency_key="erp-sandbox-refund-"+request)
    if result.get("amount")!=AMOUNT or result.get("currency")!="aed" or result.get("payment_intent")!=intent_id:
        raise ValueError("Unexpected refund response")
    return {"invoice":evidence["invoice"],"refund":identifier(result.get("id"),"re_"),
        "status":result.get("status")}

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action",choices=["checkout","listen","cancel-at-period-end","refund-review","refund-test"])
    parser.add_argument("--request")
    parser.add_argument("--invoice")
    parser.add_argument("--local-status",help="Optional disposable local Supabase status JSON for automatic test posting")
    args=parser.parse_args()
    import stripe
    stripe=provider_client(stripe,test_key(os.environ.get("STRIPE_TEST_SECRET_KEY")))
    customer=identifier(os.environ.get("STRIPE_TEST_CUSTOMER_ID"),"cus_")
    price=identifier(os.environ.get("STRIPE_TEST_PRICE_ID"),"price_")
    if args.action=="checkout":
        print(checkout(stripe,customer,price,request_key(args.request)))
        return
    subscription=identifier(os.environ.get("STRIPE_TEST_SUBSCRIPTION_ID"),"sub_")
    bound_subscription(stripe,customer,subscription,price)
    if args.action=="cancel-at-period-end":
        result=stripe.Subscription.modify(subscription,cancel_at_period_end=True,
            idempotency_key="erp-sandbox-cancel-"+request_key(args.request))
        if result.get("livemode") is not False or result.get("cancel_at_period_end") is not True:
            raise ValueError("Cancellation not confirmed")
        print("SANDBOX_CANCELLATION_SCHEDULED")
        return
    if args.action in ("refund-review","refund-test"):
        invoice=stripe.Invoice.retrieve(identifier(args.invoice,"in_"))
        evidence=invoice_evidence(invoice,customer,subscription,price)
        if args.action=="refund-review":
            print(json.dumps(evidence))
            print("REVIEW ONLY: no refund issued")
            return
        print(json.dumps(refund_test(stripe,invoice,customer,subscription,price,request_key(args.request))))
        return
    secret=os.environ.get("STRIPE_TEST_WEBHOOK_SECRET","")
    if not secret.startswith("whsec_"):
        raise ValueError("Sandbox webhook secret required")
    path=os.environ.get("ERP_STRIPE_TEST_INBOX",str(Path.home()/".erp-sandbox"/"stripe-test.sqlite3"))
    bridge_config=None
    if args.local_status:
        from m22_stripe_to_erp_local import local_stack
        with open(args.local_status,encoding="utf-8") as f:
            bridge_config=json.load(f)
        local_stack(bridge_config)
    class Handler(BaseHTTPRequestHandler):
        def log_message(self,*args):
            pass
        def do_GET(self):
            self.send_response(200 if self.path in ("/success","/cancel") else 404)
            self.end_headers()
            self.wfile.write(b"Sandbox only. Redirect does not activate ERP access.")
        def do_POST(self):
            if self.path!="/webhook":
                self.send_error(404)
                return
            try:
                self.connection.settimeout(10)
                length=int(self.headers.get("Content-Length","-1"))
                if not 0<length<=MAX_BODY:
                    raise ValueError("Invalid body length")
                body=self.rfile.read(length)
                if len(body)!=length:
                    raise ValueError("Truncated body")
                event=verify_event(stripe,body,self.headers.get("Stripe-Signature"),secret)
            except Exception:
                self.send_error(400,"Invalid sandbox webhook")
                return
            try:
                with closing(open_inbox(path)) as conn:
                    decision=handle_event(stripe,conn,event,customer,subscription,price)
                    if bridge_config is not None and decision in ("review_payment","duplicate_event") and event.get("type")=="invoice.payment_succeeded":
                        from m22_stripe_to_erp_local import canonical_payment,post_local
                        row=conn.execute("SELECT invoice FROM events WHERE id=? AND decision='review_payment'",(event["id"],)).fetchone()
                        if not row or not row[0]:
                            raise ValueError("Missing durable success receipt")
                        evidence=canonical_payment(stripe,row[0],customer,subscription,price)
                        post_local(bridge_config,event["id"],evidence)
            except Exception:
                self.send_error(503,"Sandbox evidence requires retry or review")
                return
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"ok")
    # Local operator process only, never internet-facing.
    HTTPServer(("127.0.0.1",8765),Handler).serve_forever()

if __name__=="__main__":
    try:
        main()
    except Exception:
        raise SystemExit("Sandbox action failed. Review configuration and provider dashboard locally; no secret or raw provider response logged.")
