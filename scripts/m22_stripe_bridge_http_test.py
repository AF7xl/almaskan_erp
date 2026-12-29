"""M22 entitlement regression. Disposable local Supabase only."""
import concurrent.futures
import json
import secrets
import subprocess
import sys
import urllib.error
import urllib.request
import uuid
from urllib.parse import urlparse

cfg=json.load(sys.stdin)
base=cfg["API_URL"].rstrip("/")
p=urlparse(base)
if (p.scheme,p.hostname,p.port) not in (
    ("http","localhost",54321),("http","127.0.0.1",54321)
) or p.username or p.password or p.path or p.query or p.fragment:
    raise SystemExit("REFUSED: disposable local API only")
anon=cfg.get("ANON_KEY") or cfg.get("PUBLISHABLE_KEY")
service=cfg.get("SERVICE_ROLE_KEY") or cfg.get("SECRET_KEY")
assert anon and service
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):
        return None
opener=urllib.request.build_opener(urllib.request.ProxyHandler({}),NoRedirect())

def call(path,token=None,data=None,method="POST",admin=False):
    key=service if admin else anon
    req=urllib.request.Request(base+path,method=method,
        data=None if data is None else json.dumps(data).encode(),
        headers={"apikey":key,"Authorization":"Bearer "+(token or key),
                 "Content-Type":"application/json","Prefer":"return=representation"})
    with opener.open(req,timeout=20) as response:
        body=response.read()
        return json.loads(body) if body else None

def denied(fn,statuses=(400,401,403,404,409)):
    try:
        fn()
    except urllib.error.HTTPError as e:
        assert e.code in statuses,e.code
        return
    raise AssertionError("Unexpected API access")

def owner(confirmed=True):
    email="ci-m21-"+uuid.uuid4().hex+"@example.com"
    password=secrets.token_urlsafe(24)
    result=call("/auth/v1/admin/users",data={"email":email,"password":password,
                                            "email_confirm":confirmed},admin=True)
    return result["id"],email,password

def login(account):
    return call("/auth/v1/token?grant_type=password",
                data={"email":account[1],"password":account[2]})["access_token"]

def sql(query,variables=None,expected=True):
    args=["docker","exec","-i","supabase_db_almaskan_erp_local",
          "psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1"]
    for k,v in (variables or {}).items():
        args.extend(["-v",f"{k}={v}"])
    result=subprocess.run(args,input=query,text=True,capture_output=True,timeout=30)
    assert (result.returncode==0)==expected,result.stderr
    return result.stdout.strip()

def provision(request,account,legal="CI construction",short="CI",name="Synthetic owner",expected=True):
    return sql("select erp_private.provision_erp_tenant(:'request'::uuid,:'owner'::uuid,:'legal',:'short',:'name');",
               {"request":request,"owner":account[0],"legal":legal,"short":short,"name":name},expected)


import calendar
import copy
import hashlib
import hmac
import sqlite3
import time
from datetime import datetime
from types import SimpleNamespace
from unittest.mock import Mock
from zoneinfo import ZoneInfo
import stripe
from m22_stripe_sandbox import verify_event,handle_event
from m22_stripe_to_erp_local import reconcile_inbox,canonical_payment,local_stack,post_local

a,b=owner(),owner()
aid=int(provision(str(uuid.uuid4()),a))
bid=int(provision(str(uuid.uuid4()),b))
at,bt=login(a),login(b)
status=lambda token:call("/rest/v1/rpc/erp_my_subscription",token,{})
assert status(at)["state"]=="unsubscribed"
assert status(bt)["state"]=="unsubscribed"
sql("insert into erp_private.stripe_test_bindings values (:'company'::integer,'cus_fixture','sub_fixture','price_fixture');",{"company":aid})
today=datetime.now(ZoneInfo("Asia/Dubai")).date()
year=today.year+(today.month==12)
month=today.month%12+1
end=today.replace(year=year,month=month,day=min(today.day,calendar.monthrange(year,month)[1]))
zone=ZoneInfo("Asia/Dubai")
stamp=lambda d:int(datetime(d.year,d.month,d.day,tzinfo=zone).timestamp())
invoice={"id":"in_fixture","object":"invoice","livemode":False,"customer":"cus_fixture",
 "subscription":"sub_fixture","currency":"aed","status":"paid","amount_paid":39900,
 "amount_remaining":0,"paid_out_of_band":False,"payment_intent":"pi_fixture",
 "collection_method":"charge_automatically","billing_reason":"subscription_create",
 "lines":{"has_more":False,"data":[{"price":{"id":"price_fixture"},"quantity":1,
 "proration":False,"amount":39900,"period":{"start":stamp(today),"end":stamp(end)}}]}}
price={"id":"price_fixture","active":True,"livemode":False,"currency":"aed","unit_amount":39900,
 "type":"recurring","billing_scheme":"per_unit","recurring":{"interval":"month","interval_count":1,"usage_type":"licensed"}}
intent={"id":"pi_fixture","livemode":False,"customer":"cus_fixture","currency":"aed",
 "status":"succeeded","amount_received":39900,"latest_charge":"ch_fixture"}
charge={"id":"ch_fixture","livemode":False,"customer":"cus_fixture","payment_intent":"pi_fixture",
 "paid":True,"captured":True,"disputed":False,"refunded":False,"currency":"aed","amount_captured":39900,"amount_refunded":0}
# Exercise the current provider contract observed on the connected sandbox.
invoice.pop("subscription")
invoice.pop("payment_intent")
invoice.pop("paid_out_of_band")
invoice["parent"]={"type":"subscription_details","subscription_details":{"subscription":"sub_fixture"}}
line=invoice["lines"]["data"][0]
line.pop("price")
line.pop("proration")
line.update({"invoice":"in_fixture","livemode":False,"currency":"aed",
 "pricing":{"type":"price_details","price_details":{"price":"price_fixture"}},
 "parent":{"type":"subscription_item_details","subscription_item_details":{
 "subscription":"sub_fixture","proration":False}}})
invoice_payment={"object":"invoice_payment","invoice":"in_fixture","status":"paid",
 "amount_paid":39900,"currency":"aed","livemode":False,
 "payment":{"type":"payment_intent","payment_intent":"pi_fixture"}}
api=SimpleNamespace(
 InvoicePayment=SimpleNamespace(list=Mock(return_value={"has_more":False,"data":[invoice_payment]})),
 Customer=SimpleNamespace(retrieve=Mock(return_value={"id":"cus_fixture","livemode":False})),
 Price=SimpleNamespace(retrieve=Mock(return_value=price)),
 Subscription=SimpleNamespace(retrieve=Mock(return_value={"id":"sub_fixture","livemode":False,
 "customer":"cus_fixture","items":{"has_more":False,"data":[{"price":{"id":"price_fixture"},"quantity":1}]}})),
 Invoice=SimpleNamespace(retrieve=Mock(return_value=invoice)),
 PaymentIntent=SimpleNamespace(retrieve=Mock(return_value=intent)),
 Charge=SimpleNamespace(retrieve=Mock(return_value=charge)))
conn=sqlite3.connect(":memory:")
conn.execute("CREATE TABLE events(id TEXT PRIMARY KEY,kind TEXT,decision TEXT,invoice TEXT)")
conn.execute("CREATE TABLE invoice_evidence(invoice TEXT PRIMARY KEY,period_start INTEGER,period_end INTEGER)")
def event(eid):
    raw=json.dumps({"id":eid,"object":"event","livemode":False,"type":"invoice.payment_succeeded",
        "data":{"object":copy.deepcopy(invoice)}}).encode()
    ts=int(time.time())
    secret="whsec_synthetic_bridge"
    sig=hmac.new(secret.encode(),str(ts).encode()+b"."+raw,hashlib.sha256).hexdigest()
    return verify_event(stripe,raw,f"t={ts},v1={sig}",secret)
def sync():
    return reconcile_inbox(api,conn,cfg,"cus_fixture","sub_fixture","price_fixture")
assert handle_event(api,conn,event("evt_first"),"cus_fixture","sub_fixture","price_fixture")=="review_payment"
assert handle_event(api,conn,event("evt_first"),"cus_fixture","sub_fixture","price_fixture")=="duplicate_event"
# Signature verification uses the actual SDK. Stripe network responses are fixtures.
assert sync()=={"posted":1,"duplicate":0,"review":0}
assert status(at)["state"]=="active"
assert status(at)["access_ends_before"]==end.isoformat()
assert status(bt)["state"]=="unsubscribed"
assert call("/rest/v1/erp_company?select=id",at,method="GET")==[{"id":aid}]
assert call("/rest/v1/erp_company?select=id",bt,method="GET")==[]
assert handle_event(api,conn,event("evt_second"),"cus_fixture","sub_fixture","price_fixture")=="review_payment"
assert sync()=={"posted":0,"duplicate":2,"review":0}
assert sql("select count(*) from erp_private.stripe_test_invoices;")=="1"
assert sql("select count(*) from erp_private.stripe_test_events;")=="2"
assert sql("select count(*) from erp_private.saas_subscription_periods where company_id=:'company'::integer;",{"company":aid})=="1"
# Refunded or mismatched evidence never creates another entitlement.
charge["amount_refunded"]=39900
assert sync()=={"posted":0,"duplicate":0,"review":2}
charge["amount_refunded"]=0
evidence=canonical_payment(api,"in_fixture","cus_fixture","sub_fixture","price_fixture")
for field,value in (("customer","cus_wrong"),("invoice","in_other"),("end","2099-01-01")):
    bad=dict(evidence,**{field:value})
    try:
        post_local(cfg,"evt_invalid",bad)
    except ValueError:
        pass
    else:
        raise AssertionError("Conflicting payment accepted")
try:
    local_stack({"API_URL":"https://example.supabase.co"})
except ValueError:
    pass
else:
    raise AssertionError("Hosted target accepted")
assert sql("select count(*) from unnest(array['anon','authenticated','service_role']) r where has_function_privilege(r,'erp_private.apply_stripe_test_invoice(text,text,text,text,text,text,bigint,text,date,date,boolean)','execute');")=="0"
denied(lambda:call("/rest/v1/rpc/apply_stripe_test_invoice",bt,{}))
assert sql("select count(*) from erp_private.stripe_test_invoices;")=="1"
# A second verified monthly invoice advances coverage once, not on event replay.
next_year=end.year+(end.month==12)
next_month=end.month%12+1
next_end=end.replace(year=next_year,month=next_month,day=min(end.day,calendar.monthrange(next_year,next_month)[1]))
invoice["id"]="in_renewal"
invoice["billing_reason"]="subscription_cycle"
line["invoice"]="in_renewal"
line["period"]={"start":stamp(end),"end":stamp(next_end)}
invoice_payment["invoice"]="in_renewal"
invoice_payment["payment"]["payment_intent"]="pi_renewal"
intent["id"]="pi_renewal"
intent["latest_charge"]="ch_renewal"
charge["id"]="ch_renewal"
charge["payment_intent"]="pi_renewal"
assert handle_event(api,conn,event("evt_renewal"),"cus_fixture","sub_fixture","price_fixture")=="review_payment"
renewal=canonical_payment(api,"in_renewal","cus_fixture","sub_fixture","price_fixture")
assert post_local(cfg,"evt_renewal",renewal)=="posted"
assert post_local(cfg,"evt_renewal",renewal)=="duplicate"
assert sql("select count(*) from erp_private.saas_subscription_periods where company_id=:'company'::integer;",{"company":aid})=="2"
assert sql("select erp_private.saas_entitlement(:'company'::integer,:'day'::date)->>'state';",{"company":aid,"day":end.isoformat()})=="active"
assert sql("select erp_private.saas_entitlement(:'company'::integer,:'day'::date)->>'access_ends_before';",{"company":aid,"day":end.isoformat()})==next_end.isoformat()
conn.close()
print("M22_STRIPE_CURRENT_FORMAT_SIGNED_RENEWAL_ATOMIC_ACTIVATION_PASS")

# M28: the signed durable inbox drains through the real local SQL binding and
# ledger. Provider retrieval is mocked; no actual Stripe network request.
from tempfile import TemporaryDirectory
from pathlib import Path
from m28_stripe_event_worker import accept,open_queue,process,lookup_local
third_year=next_end.year+(next_end.month==12)
third_month=next_end.month%12+1
third_end=next_end.replace(year=third_year,month=third_month,
 day=min(next_end.day,calendar.monthrange(third_year,third_month)[1]))
invoice["id"]="in_third"
line["invoice"]="in_third"
line["period"]={"start":stamp(next_end),"end":stamp(third_end)}
invoice_payment["invoice"]="in_third"
invoice_payment["payment"]["payment_intent"]="pi_third"
intent["id"]="pi_third"
intent["latest_charge"]="ch_third"
charge["id"]="ch_third"
charge["payment_intent"]="pi_third"
receipt={"id":"evt_m28third","object":"event","livemode":False,
 "type":"invoice.paid","data":{"object":copy.deepcopy(invoice)}}
raw=json.dumps(receipt).encode()
ts=int(time.time())
secret="whsec_synthetic_m28bridge"
sig=hmac.new(secret.encode(),str(ts).encode()+b"."+raw,hashlib.sha256).hexdigest()
with TemporaryDirectory() as directory:
    path=Path(directory)/"receipts.db"
    queue=open_queue(path)
    assert accept(queue,stripe,raw,f"t={ts},v1={sig}",secret)=="queued"
    queue.close()
    queue=open_queue(path)
    result=process(queue,api,lambda eid:receipt,lambda c:lookup_local(cfg,c),
                  lambda eid,ev:post_local(cfg,eid,ev))
    assert result["posted"]==1 and result["review"]==0,result
    assert accept(queue,stripe,raw,f"t={ts},v1={sig}",secret)=="duplicate"
    assert process(queue,api,lambda eid:receipt,lambda c:lookup_local(cfg,c),
                  lambda eid,ev:post_local(cfg,eid,ev))["posted"]==0
    queue.close()
assert sql("select count(*) from erp_private.saas_subscription_periods where company_id=:'company'::integer;",{"company":aid})=="3"
assert status(bt)["state"]=="unsubscribed"
assert sql("select erp_private.saas_entitlement(:'company'::integer,:'day'::date)->>'access_ends_before';",{"company":aid,"day":next_end.isoformat()})==third_end.isoformat()
print("M28_SIGNED_DURABLE_RECEIPT_REAL_LOCAL_LEDGER_PASS")
