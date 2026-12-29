"""M32: bind an actual sandbox Checkout to the SAME approved local applicant.
No hosted operation; never posts a payment. The signed receipt worker must
independently verify and post the invoice after the binding is installed.
"""
import argparse
from contextlib import closing
import json
import os
import subprocess
import sys
import time
from urllib.parse import urlsplit
import uuid

from m22_stripe_sandbox import (provider_client, test_key, identifier, AMOUNT,
    validate_price, check_customer, bound_subscription)
from m22_stripe_to_erp_local import local_stack, canonical_payment
from m28_stripe_event_worker import open_queue
from m32_mailpit_signup import APPLICANT

# Confirmed catalog in the dedicated InfitBooks sandbox. A different catalog
# requires code review: a caller cannot substitute another price.
PRICE = "price_1UnBSeBJOi9Cy2YPvsxdDH2u"
RETURN = "http://127.0.0.1:3003/"


def query(config, sql, **params):
    args = local_stack(config)
    for k, v in params.items():
        args.extend(["-v", f"{k}={v}"])
    result = subprocess.run(args, input=sql, text=True, capture_output=True, timeout=30)
    if result.returncode:
        raise ValueError("Local database query failed")
    return result.stdout.strip()


def applicant(config, email):
    if not APPLICANT.fullmatch(email):
        raise ValueError("Synthetic reviewed applicant required")
    row = query(config, """select json_build_object('company',r.company_id,
        'request',r.request_id,'owner',a.id)
        from erp_private.registration_requests r join auth.users a on a.id=r.applicant
        where a.email=:'email' and r.state='approved' and r.reviewed_by is not null
          and a.email_confirmed_at is not null and r.company_id>2
          and exists(select 1 from public.erp_members m where m.user_id=a.id and m.company_id=r.company_id and m.active and m.role='admin')
          and (select count(*) from public.erp_company_access c where c.user_id=a.id)=1
          and exists(select 1 from public.erp_company_access c where c.user_id=a.id and c.company_id=r.company_id);""", email=email)
    if not row:
        raise ValueError("Applicant is not approved")
    result=json.loads(row)
    if type(result["company"]) is not int or result["company"]<=2:
        raise ValueError("Synthetic company required")
    result["request"]=str(uuid.UUID(result["request"]))
    result["owner"]=str(uuid.UUID(result["owner"]))
    return result


def existing_binding(config, company):
    raw=query(config,"""select json_build_object('customer',customer_id,
        'subscription',subscription_id,'price',price_id)
        from erp_private.stripe_test_bindings where company_id=:'company'::integer;""",
        company=company)
    return json.loads(raw) if raw else None


def init_attempts(conn):
    conn.execute("""CREATE TABLE IF NOT EXISTS m32_attempts(
        request TEXT PRIMARY KEY, company INTEGER NOT NULL UNIQUE,
        owner TEXT NOT NULL UNIQUE, created INTEGER NOT NULL,
        customer TEXT UNIQUE, checkout TEXT UNIQUE)""")
    conn.execute("""CREATE TABLE IF NOT EXISTS m37_checkout_plans(
        request TEXT PRIMARY KEY, price TEXT NOT NULL, amount INTEGER NOT NULL CHECK(amount IN (39900,44900)))""")
    conn.commit()


def catalog(plan, complete_price=None):
    if plan=="standard":
        return PRICE,39900
    if plan=="complete":
        price=identifier(complete_price,"price_")
        if price==PRICE:
            raise ValueError("Distinct Complete price required")
        return price,44900
    raise ValueError("Unknown plan")


def checkout_plan(conn,request,price,amount,create):
    if not create:
        saved=conn.execute('SELECT price,amount FROM m37_checkout_plans WHERE request=?',(request,)).fetchone()
        if (saved is None and amount!=39900) or (saved is not None and saved!=(price,amount)):
            raise ValueError('Complete attempt absent or plan changed')
        return
    with conn:
        conn.execute("BEGIN IMMEDIATE")
        saved=conn.execute("SELECT price,amount FROM m37_checkout_plans WHERE request=?",(request,)).fetchone()
        if saved is None:
            old=conn.execute("SELECT 1 FROM m32_attempts WHERE request=?",(request,)).fetchone()
            if old and amount!=39900:
                raise ValueError("Existing Standard attempt cannot switch plans")
            if not create and amount!=39900:
                raise ValueError("Complete attempt not found")
            if create:
                conn.execute("INSERT INTO m37_checkout_plans VALUES(?,?,?)",(request,price,amount))
        elif saved!=(price,amount):
            raise ValueError("Plan changed; reconcile original checkout")


def checkout_identity(session, customer, request):
    sid=identifier(session.get("id"),"cs_test_")
    if (session.get("livemode") is not False or session.get("customer")!=customer
        or session.get("client_reference_id")!=request or session.get("mode")!="subscription"):
        raise ValueError("Checkout identity mismatch")
    return sid


def checked_session(session, customer, request,expected_amount=AMOUNT):
    if type(expected_amount) is not int or expected_amount not in (39900,44900):
        raise ValueError('Unapproved plan amount')
    sid=checkout_identity(session,customer,request)
    if (session.get("status")!="complete" or session.get("payment_status")!="paid"
        or session.get("currency")!="aed" or type(session.get("amount_total")) is not int
        or session["amount_total"]!=expected_amount):
        raise ValueError("Checkout not completed and paid")
    return sid,identifier(session.get("subscription"),"sub_")


def prepare(config,conn,api,row,plan='standard',complete_price=None):
    price_id,amount=catalog(plan,complete_price)
    if existing_binding(config,row["company"]):
        raise ValueError("Existing payment binding requires review; never overwrite")
    entitlement=query(config,"""select erp_private.saas_entitlement(:'company'::integer,
        (statement_timestamp() at time zone 'Asia/Dubai')::date)->>'state';""",
        company=row["company"])
    if entitlement not in ("trial","unsubscribed"):
        raise ValueError("Only approved trial or unsubscribed applicant")
    price=api.Price.retrieve(price_id)
    validate_price(price,price_id,amount)
    if price.get("tax_behavior")!="inclusive":
        raise ValueError("Unexpected sandbox price tax behavior")
    request=row["request"]
    checkout_plan(conn,request,price_id,amount,True)
    with conn:
        conn.execute("BEGIN IMMEDIATE")
        conn.execute("INSERT OR IGNORE INTO m32_attempts(request,company,owner,created) VALUES(?,?,?,?)",
                     (request,row["company"],row["owner"],int(time.time())))
        a=conn.execute("SELECT company,owner,created,customer,checkout FROM m32_attempts WHERE request=?",(request,)).fetchone()
        if not a or a[:2]!=(row["company"],row["owner"]):
            raise ValueError("Conflicting local attempt")
        if not a[3]:
            if int(time.time())-a[2]>23*3600:
                raise ValueError("Stale incomplete attempt: reconcile in Stripe before retry")
            customer=api.Customer.create(description="InfitBooks synthetic local checkout "+request,
                                          idempotency_key="m32-customer-"+request)
            cid=identifier(customer.get("id"),"cus_")
            check_customer(customer,cid)
            conn.execute("UPDATE m32_attempts SET customer=? WHERE request=?",(cid,request))
        else:
            cid=a[3]
    check_customer(api.Customer.retrieve(cid),cid)
    with conn:
        conn.execute("BEGIN IMMEDIATE")
        a=conn.execute("SELECT created,checkout FROM m32_attempts WHERE request=?",(request,)).fetchone()
        if a[1]:
            session=api.checkout.Session.retrieve(a[1])
        else:
            if int(time.time())-a[0]>23*3600:
                raise ValueError("Stale incomplete attempt: reconcile in Stripe before retry")
            subscriptions=api.Subscription.list(customer=cid,status="all",limit=100)
            if subscriptions.get("has_more") is not False or subscriptions.get("data")!=[]:
                raise ValueError("Existing subscription requires review")
            session=api.checkout.Session.create(customer=cid,mode="subscription",
                line_items=[{"price":price_id,"quantity":1}],client_reference_id=request,
                integration_identifier="almaskan-erp-sandbox-kqvtrnpx",
                allow_promotion_codes=False,automatic_tax={"enabled":False},success_url=RETURN,cancel_url=RETURN,
                idempotency_key="m32-checkout-"+request)
            sid=checkout_identity(session,cid,request)
            conn.execute("UPDATE m32_attempts SET checkout=? WHERE request=?",(sid,request))
        sid=checkout_identity(session,cid,request)
        if session.get("status")!="open":
            raise ValueError("Existing checkout is no longer open; use bind or review")
        url=urlsplit(session.get("url") or "")
        if url.scheme!="https" or url.netloc!="checkout.stripe.com":
            raise ValueError("Unexpected sandbox Checkout URL")
    return session["url"]


def bind(config,conn,api,row,plan='standard',complete_price=None):
    price_id,amount=catalog(plan,complete_price)
    checkout_plan(conn,row['request'],price_id,amount,False)
    a=conn.execute("SELECT company,owner,customer,checkout FROM m32_attempts WHERE request=?",
                   (row["request"],)).fetchone()
    if not a or a[:2]!=(row["company"],row["owner"]) or not a[2] or not a[3]:
        raise ValueError("No matching durable local attempt")
    cid,sid=a[2:]
    session=api.checkout.Session.retrieve(sid)
    actual,sub=checked_session(session,cid,row["request"],amount)
    if actual!=sid:
        raise ValueError("Checkout identity changed")
    subscription=bound_subscription(api,cid,sub,price_id)
    invoice=identifier(subscription.get("latest_invoice"),"in_")
    if session.get("invoice") not in (None,invoice):
        raise ValueError("Invoice mismatch")
    if api.Invoice.retrieve(invoice).get("billing_reason")!="subscription_create":
        raise ValueError("Initial invoice required, not renewal")
    if amount==44900:
        canonical_payment(api,invoice,cid,sub,price_id,expected_amount=amount)
    else:
        canonical_payment(api,invoice,cid,sub,price_id)
    expected={"customer":cid,"subscription":sub,"price":price_id}
    # Revalidate the trusted applicant and owner inside the INSERT; no
    # metadata/redirect can choose a tenant, and no paid period is written.
    insert="""insert into erp_private.stripe_test_bindings(company_id,customer_id,subscription_id,price_id)
        select r.company_id,:'customer',:'subscription',:'price'
        from erp_private.registration_requests r join auth.users a on a.id=r.applicant
        where r.request_id=:'request'::uuid and r.applicant=:'owner'::uuid
          and r.company_id=:'company'::integer and r.company_id>2
          and r.state='approved' and r.reviewed_by is not null and a.email_confirmed_at is not null
          and exists(select 1 from public.erp_members m where m.user_id=a.id and m.company_id=r.company_id and m.active and m.role='admin')
          and (select count(*) from public.erp_company_access c where c.user_id=a.id)=1
          and exists(select 1 from public.erp_company_access c where c.user_id=a.id and c.company_id=r.company_id)
        on conflict(company_id) do nothing;"""
    if amount==44900:
        insert=insert.replace("subscription_id,price_id)","subscription_id,price_id,amount_fils)").replace(":'subscription',:'price'",":'subscription',:'price',44900")
    query(config,insert,customer=cid,subscription=sub,price=price_id,**row)
    if existing_binding(config,row["company"])!=expected:
        raise ValueError("Local payment binding conflict")
    if amount==44900 and query(config,"select amount_fils from erp_private.stripe_test_bindings where company_id=:'company'::int;",company=row["company"])!="44900":
        raise ValueError("Complete payment binding conflict")
    return invoice


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action",choices=("checkout","bind"))
    parser.add_argument("--applicant",required=True)
    parser.add_argument("--inbox",required=True)
    parser.add_argument("--plan",choices=("standard","complete"),default="standard")
    args=parser.parse_args()
    config=json.load(sys.stdin)
    local_stack(config)
    row=applicant(config,args.applicant)
    import stripe
    api=provider_client(stripe,test_key(os.environ.get("STRIPE_TEST_SECRET_KEY")))
    with closing(open_queue(args.inbox)) as conn:
        init_attempts(conn)
        if args.action=="checkout":
            print("SANDBOX_CHECKOUT_URL:",prepare(config,conn,api,row,args.plan,os.environ.get("STRIPE_TEST_COMPLETE_PRICE_ID")))
        else:
            bind(config,conn,api,row,args.plan,os.environ.get("STRIPE_TEST_COMPLETE_PRICE_ID"))
            print("M32_LOCAL_STRIPE_BINDING_READY: no payment posted; drain signed receipts next.")

if __name__=="__main__":
    try:
        main()
    except Exception:
        raise SystemExit("M32 sandbox step refused or failed. Review local applicant, provider state and inbox privately; no hosted action.")
