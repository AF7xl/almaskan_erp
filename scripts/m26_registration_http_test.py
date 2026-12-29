"""M26 signed-token registration acceptance. Disposable local only."""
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

def owner(confirmed=True, applicant=False):
    email=("erp-applicant-"+uuid.uuid4().hex[:12] if applicant else "ci-m21-"+uuid.uuid4().hex)+"@example.com"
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


import base64
import hashlib
import hmac
import struct
import time


def enroll(token):
    factor=call("/auth/v1/factors",token,{"factor_type":"totp","friendly_name":"CI operator"})
    secret=factor["totp"]["secret"]
    raw=base64.b32decode(secret+"="*((8-len(secret)%8)%8),casefold=True)
    challenge=call("/auth/v1/factors/"+factor["id"]+"/challenge",token,{})
    counter=int(time.time())//30
    digest=hmac.new(raw,struct.pack(">Q",counter),hashlib.sha1).digest()
    offset=digest[-1]&15
    code=str((struct.unpack(">I",digest[offset:offset+4])[0]&0x7fffffff)%1000000).zfill(6)
    result=call("/auth/v1/factors/"+factor["id"]+"/verify",token,{"challenge_id":challenge["id"],"code":code})
    return result["access_token"],factor["id"]

def registered_applicant():
    # Separate disposable CI workflow opts into genuine email confirmation.
    # The regular validation path retains its existing preconfirmed fixture.
    import os
    from m32_mailpit_signup import wait_for_signup_hash
    if os.environ.get("GITHUB_ACTIONS") != "true":
        raise RuntimeError("Mailpit signup rehearsal is isolated to disposable CI")
    email="erp-applicant-"+uuid.uuid4().hex[:12]+"@example.com"
    password=secrets.token_urlsafe(24)
    signup=call("/auth/v1/signup",data={"email":email,"password":password})
    if not isinstance(signup,dict) or signup.get("access_token") or signup.get("session"):
        raise RuntimeError("Unconfirmed applicant must not receive a session")
    denied(lambda:login((None,email,password)))
    token_hash=wait_for_signup_hash(email,base)
    verified=call("/auth/v1/verify",data={"token_hash":token_hash,"type":"signup"})
    user=verified.get("user",{})
    if not verified.get("access_token") or user.get("email")!=email or not user.get("email_confirmed_at"):
        raise RuntimeError("Email verification did not establish expected identity")
    print("M32_REAL_SIGNUP_EMAIL_DELIVERY_AND_CONFIRMATION_PASS")
    return user["id"],email,password


if sys.argv[1:] not in ([],["--mailpit-signup"]):
    raise SystemExit("Unknown registration test arguments")
app=registered_applicant() if sys.argv[1:]==["--mailpit-signup"] else owner(applicant=True)
other,op=owner(),owner()
at,bt,ot=login(app),login(other),login(op)
sql("insert into erp_private.saas_operators(user_id) values(:'user'::uuid);",{"user":op[0]})
def rpc(name,token,args=None):
    return call("/rest/v1/rpc/"+name,token,args or {})
details={"p_legal":"CI registration sample","p_short":"CI sample","p_name":"Synthetic applicant"}
assert rpc("erp_registration_status",at) is None
denied(lambda:rpc("erp_request_registration",at,details))
sql("update erp_private.registration_gate set enabled=true;")
assert rpc("erp_registration_status",at)=={"state":"not_requested"}
assert rpc("erp_request_registration",at,details)=={"state":"pending"}
assert rpc("erp_request_registration",at,details)=={"state":"pending"}
denied(lambda:rpc("erp_request_registration",at,{**details,"p_legal":"Changed"}))
assert rpc("erp_registration_status",bt)=={"state":"not_requested"}
assert call("/rest/v1/erp_company?select=id",at,method="GET")==[]
for token in (at,bt,ot,None):
    denied(lambda:rpc("erp_registration_queue",token))
strong,_=enroll(ot)
queue=rpc("erp_registration_queue",strong)
assert len(queue)==1 and queue[0]["legal_name"]==details["p_legal"]
request=queue[0]["request_id"]
review={"p_request":request,"p_decision":"approved","p_reference":"CI approval"}
for token in (at,bt,ot,None):
    denied(lambda:rpc("erp_review_registration",token,review))
result=rpc("erp_review_registration",strong,review)
assert result["state"]=="approved" and result["company_id"]>2
assert rpc("erp_review_registration",strong,review)==result
denied(lambda:rpc("erp_review_registration",strong,{**review,"p_decision":"rejected"}))
assert rpc("erp_my_subscription",at)["state"]=="unsubscribed"
assert call("/rest/v1/erp_company?select=id",at,method="GET")==[]
# M34 candidate is installed only by the disposable M32/M34 workflow.
import os
if os.environ.get("M34_FOUNDER_TEST")=="1":
    from datetime import datetime,timezone,timedelta
    today=(datetime.now(timezone.utc)+timedelta(hours=4)).date()
    month=today.replace(day=1).isoformat()
    target=result["company_id"]
    def founder(action,payload,request=None,token=strong):
        return rpc("erp_founder_command",token,{"p_request":request or str(uuid.uuid4()),"p_action":action,"p_payload":payload})
    def snapshot(token=strong):
        return rpc("erp_founder_snapshot",token,{"p_month":month})
    grant={"company":target,"revision":0,"days":30,"reference":"CI complimentary approval"}
    grant_request=str(uuid.uuid4())
    for token in (at,bt,ot,None):
        denied(lambda:founder("grant_free",grant,token=token))
        denied(lambda:snapshot(token))
    assert founder("grant_free",grant,grant_request)=={"recorded":True}
    assert founder("grant_free",grant,grant_request)=={"recorded":True}
    denied(lambda:founder("grant_free",{**grant,"days":90},grant_request))
    denied(lambda:founder("grant_free",grant))
    assert rpc("erp_my_subscription",at)["state"]=="complimentary"
    assert call("/rest/v1/erp_company?select=id",at,method="GET")==[{"id":target}]
    assert call("/rest/v1/erp_company?select=id",strong,method="GET")==[]
    assert sql("select count(*) from erp_private.saas_subscription_periods;")=="0"
    # An expired grant does not grant access at its inclusive boundary.
    assert sql("select erp_private.saas_entitlement(:'c'::integer,:'d'::date)->>'state';",{"c":target,"d":str(today+timedelta(days=30))})=="unsubscribed"
    assert snapshot()["income_fils"]==0
    assert founder("end_free",{"company":target,"revision":1,"reference":"CI revoke"})=={"recorded":True}
    assert rpc("erp_my_subscription",at)["state"]=="unsubscribed"
    assert call("/rest/v1/erp_company?select=id",at,method="GET")==[]
    # Monthly financial ledger is separate; operator identity is enforced.
    expense={"kind":"expense","category":"hosting","amount_fils":9200,"date":str(today),"reference":"CI-hosting-unique"}
    income={"kind":"income","category":"other_income","amount_fils":39900,"date":str(today),"reference":"CI-income-unique"}
    exp_request=str(uuid.uuid4())
    assert founder("record_cash",expense,exp_request)=={"recorded":True}
    assert founder("record_cash",expense,exp_request)=={"recorded":True}
    denied(lambda:founder("record_cash",expense))
    denied(lambda:founder("record_cash",{**expense,"amount_fils":-1,"reference":"CI invalid"}))
    assert founder("record_cash",income)=={"recorded":True}
    assert snapshot()["income_fils"]==39900 and snapshot()["expense_fils"]==9200
    assert founder("reverse_cash",{"entry":exp_request,"reference":"CI expense correction"})=={"recorded":True}
    assert snapshot()["expense_fils"]==0
    print("M34_COMPLIMENTARY_REVOKE_EXPIRY_LEDGER_MFA_PASS")
rpc("erp_saas_operator_command",strong,{"p_request":str(uuid.uuid4()),"p_company":result["company_id"],"p_action":"start_trial","p_revision":0,"p_reason":"approved_trial","p_reference":"CI trial consent"})
assert rpc("erp_my_subscription",at)["state"]=="trial"
assert call("/rest/v1/erp_company?select=id",at,method="GET")==[{"id":result["company_id"]}]
assert call("/rest/v1/erp_company?select=id",bt,method="GET")==[]
# Exercise an actual newly provisioned company (not the legacy seed tenants).
# Every business write below uses the customer's own signed token.
from datetime import datetime,timezone,timedelta
company=result["company_id"]
day=(datetime.now(timezone.utc)+timedelta(hours=4)).date().isoformat()
def add(table,payload,token=at):
    return call("/rest/v1/"+table,token,{"company_id":company,**payload})[0]
def patch(table,ident,payload):
    rows=call("/rest/v1/"+table+"?id=eq."+str(ident),at,payload,method="PATCH")
    assert len(rows)==1
    return rows[0]
def get(table,ident,token=at):
    return call("/rest/v1/"+table+"?id=eq."+str(ident),token,method="GET")
profile=patch("erp_company",company,{"address":"Synthetic business address","trn":"123456789012345"})
assert profile["legal_name"]==details["p_legal"]
customer=add("erp_customers",{"name":"Synthetic trial customer"})
project=add("erp_projects",{"customer_id":customer["id"],"name":"Synthetic trial project"})
add("erp_services",{"name":"Ceiling work","description":"Ceiling installation","unit":"SQM","rate_fils":10000})
quote=add("erp_quotes",{"project_id":project["id"],"kind":"quotation","subject":"Trial quote","lines":[{"description":"Ceiling installation","quantity":"100","unit":"SQM","rate":"100"}]})
assert quote["net_fils"]==1000000
quote=patch("erp_quotes",quote["id"],{"status":"issued"})
quote=patch("erp_quotes",quote["id"],{"status":"approved"})
invoice=add("erp_invoices",{"project_id":project["id"],"quote_id":quote["id"],"kind":"tax_invoice","billing_mode":"full","subject":"Trial invoice","supply_date":day})
invoice=patch("erp_invoices",invoice["id"],{"status":"issued"})
assert invoice["net_fils"]==1000000 and invoice["vat_fils"]==50000
receipt=add("erp_receipts",{"customer_id":customer["id"],"received_date":day,"amount_fils":500000,"method":"cash"})
add("erp_receipt_batches",{"receipt_id":receipt["id"],"inputs":[{"invoice_id":invoice["id"],"amount_fils":500000}]})
assert get("erp_invoice_balances",invoice["id"])[0]["outstanding_fils"]==550000
expense=add("erp_expenses",{"kind":"material","expense_date":day,"supplier":"Synthetic supplier","invoice_reference":"TRIAL-TEST","net_fils":200000,"vat_fils":10000,"allocation_inputs":[{"project_id":project["id"],"net_fils":200000}]})
assert expense["gross_fils"]==210000
report=rpc("erp_financial_report",at,{"p_company":company,"p_start":day,"p_end":day})
assert report["current"]["outstanding_fils"]==550000
for table,record in [("erp_customers",customer),("erp_projects",project),("erp_quotes",quote),("erp_invoices",invoice),("erp_expenses",expense),("erp_receipts",receipt)]:
    assert get(table,record["id"],bt)==[]
    assert get(table,record["id"],strong)==[]
denied(lambda:add("erp_customers",{"name":"Unauthorized tenant write"},bt))
# Restriction must preserve previously saved records and block even existing sessions.
rpc("erp_saas_operator_command",strong,{"p_request":str(uuid.uuid4()),"p_company":company,"p_action":"hold","p_revision":0,"p_reason":"customer_request","p_reference":"CI access restriction"})
assert get("erp_invoices",invoice["id"])==[]
denied(lambda:add("erp_customers",{"name":"Blocked trial write"}))
rpc("erp_saas_operator_command",strong,{"p_request":str(uuid.uuid4()),"p_company":company,"p_action":"release_hold","p_revision":1,"p_reason":"review_resolved","p_reference":"CI restore access"})
assert get("erp_invoice_balances",invoice["id"])[0]["outstanding_fils"]==550000
print("M26_NEW_CUSTOMER_QUOTE_INVOICE_PAYMENT_EXPENSE_REPORT_ISOLATION_PASS")
# Continue the SAME approved customer from trial to paid access. This
# invokes the trusted local fixture boundary only; the preceding M22 workflow
# independently exercises signed provider events and canonical evidence.
# It is not a real Checkout or provider webhook acceptance.
def pay_fixture(expected):
    result=subprocess.run([sys.executable,"scripts/m27_local_subscription_rehearsal.py",
                           "--applicant",app[1],"--confirm-synthetic-payment"],
                          input=json.dumps(cfg),text=True,capture_output=True,timeout=45)
    assert result.returncode==0,result.stderr
    assert result.stdout.startswith("LOCAL_PAID_REHEARSAL_"+expected.upper()+":")
pay_fixture("posted")
pay_fixture("duplicate")
assert sql("select count(*) from erp_private.saas_subscription_periods where company_id=:'company'::integer;",{"company":str(company)})=="1"
assert rpc("erp_my_subscription",at)["state"]=="active"
assert get("erp_invoice_balances",invoice["id"])[0]["outstanding_fils"]==550000
assert get("erp_invoices",invoice["id"],bt)==[]
assert get("erp_invoices",invoice["id"],strong)==[]
# Paid account uses the same records; create a new customer only as this tenant.
paid_customer=add("erp_customers",{"name":"Synthetic paid-period customer"})
assert get("erp_customers",paid_customer["id"],bt)==[]
assert len(get("erp_customers",paid_customer["id"]))==1
# No subsequent payment replay can bypass a reviewed restriction.
rpc("erp_saas_operator_command",strong,{"p_request":str(uuid.uuid4()),"p_company":company,"p_action":"hold","p_revision":2,"p_reason":"customer_request","p_reference":"CI paid-account hold"})
pay_fixture("duplicate")
assert rpc("erp_my_subscription",at)["state"]=="billing_review"
assert get("erp_invoices",invoice["id"])==[]
rpc("erp_saas_operator_command",strong,{"p_request":str(uuid.uuid4()),"p_company":company,"p_action":"release_hold","p_revision":3,"p_reason":"review_resolved","p_reference":"CI paid-account recovery"})
assert rpc("erp_my_subscription",at)["state"]=="active"
assert get("erp_invoice_balances",invoice["id"])[0]["outstanding_fils"]==550000
print("M27_SAME_CUSTOMER_TRIAL_TO_PAID_REPLAY_AND_RECOVERY_PASS")

assert rpc("erp_request_registration",bt,details)=={"state":"pending"}
second=rpc("erp_registration_queue",strong)[0]["request_id"]
assert rpc("erp_review_registration",strong,{"p_request":second,"p_decision":"rejected","p_reference":"CI rejection"})["state"]=="rejected"
assert rpc("erp_registration_status",bt)=={"state":"rejected"}
assert call("/rest/v1/erp_company?select=id",bt,method="GET")==[]
sql("update erp_private.registration_gate set enabled=false;")
assert rpc("erp_registration_queue",strong)==[]
assert sql("select count(*) from erp_private.registration_requests where state='approved' and reviewed_by is not null;")=="1"
print("M26_REGISTRATION_MFA_APPROVAL_SEPARATE_TRIAL_ISOLATION_PASS")


if os.environ.get("M34_FOUNDER_TEST")=="1":
    # A separate test tenant verifies direct bank payment, not Stripe.
    bank_owner=owner()
    bank_token=login(bank_owner)
    bank_company=int(provision(str(uuid.uuid4()),bank_owner,legal="CI bank test",short="CI bank"))
    bank_request=str(uuid.uuid4())
    bank_payload={"company":bank_company,"reference":"CI bank receipt"}
    assert founder("record_bank_payment",bank_payload,bank_request)=={"recorded":True}
    assert founder("record_bank_payment",bank_payload,bank_request)=={"recorded":True}
    assert rpc("erp_my_subscription",bank_token)["state"]=="active"
    assert snapshot()["income_fils"]==79800
    denied(lambda:founder("record_bank_payment",bank_payload))
    assert sql("select count(*) from erp_private.saas_subscription_periods where company_id=:'c'::integer;",{"c":bank_company})=="1"
    assert call("/rest/v1/erp_company?select=id",bank_token,method="GET")==[{"id":bank_company}]
    print("M34_BANK_PAYMENT_ATTESTATION_AND_NO_DUPLICATE_PASS")

if os.environ.get("M36_COMPLETE_TEST")=="1":
    assert rpc("erp_my_subscription",bank_token)["live_billing_eligible"] is False
    complete_owner=owner()
    complete_token=login(complete_owner)
    complete_company=int(provision(str(uuid.uuid4()),complete_owner,legal="CI Complete test",short="CI Complete"))
    complete_request=str(uuid.uuid4())
    complete_payload={"company":complete_company,"reference":"CI Complete receipt"}
    denied(lambda:founder("record_complete_bank_payment",complete_payload,complete_request,token=complete_token))
    assert founder("record_complete_bank_payment",complete_payload,complete_request)=={"recorded":True}
    assert founder("record_complete_bank_payment",complete_payload,complete_request)=={"recorded":True}
    denied(lambda:founder("record_bank_payment",complete_payload,complete_request))
    denied(lambda:founder("record_complete_bank_payment",complete_payload))
    entitlement=rpc("erp_my_subscription",complete_token)
    assert entitlement["state"]=="active" and entitlement["plan_code"]=="complete"
    assert entitlement["company_id"]==complete_company and entitlement["amount_fils"]==44900
    assert entitlement["live_billing_eligible"] is True
    assert snapshot()["income_fils"]==124700
    assert sql("select count(*) from erp_private.saas_complete_periods where request_id=:'r'::uuid and addon_fils=5000;",{"r":complete_request})=="1"
    rpc("erp_saas_operator_command",strong,{"p_request":str(uuid.uuid4()),"p_company":complete_company,"p_action":"hold","p_revision":0,"p_reason":"customer_request","p_reference":"CI Complete hold"})
    held=rpc("erp_my_subscription",complete_token)
    assert held["state"]=="billing_review" and held["live_billing_eligible"] is False
    rpc("erp_saas_operator_command",strong,{"p_request":str(uuid.uuid4()),"p_company":complete_company,"p_action":"release_hold","p_revision":1,"p_reason":"review_resolved","p_reference":"CI Complete restoration"})
    assert rpc("erp_my_subscription",complete_token)["live_billing_eligible"] is True
    print("M36_COMPLETE_PAYMENT_ENTITLEMENT_HOLD_AND_REPLAY_PASS")

if os.environ.get("M37_STRIPE_COMPLETE_TEST")=="1":
    stripe_owner=owner()
    stripe_token=login(stripe_owner)
    stripe_company=int(provision(str(uuid.uuid4()),stripe_owner,legal="CI Stripe Complete",short="CI Stripe"))
    sql("insert into erp_private.stripe_test_bindings(company_id,customer_id,subscription_id,price_id,amount_fils) values(:'c'::int,'cus_completefixture','sub_completefixture','price_completefixture',44900);",{"c":stripe_company})
    command="""select erp_private.apply_stripe_test_invoice('evt_completefixture','in_completefixture',
    'cus_completefixture','sub_completefixture','price_completefixture','ch_completefixture',:'amount'::bigint,'aed',
    :'today'::date,(:'today'::date+interval '1 month')::date,false);"""
    sql(command,{"amount":39900,"today":str(today)},expected=False)
    assert sql(command,{"amount":44900,"today":str(today)})=="posted"
    assert sql(command,{"amount":44900,"today":str(today)})=="duplicate"
    assert rpc("erp_my_subscription",stripe_token)["plan_code"]=="complete"
    assert rpc("erp_my_subscription",stripe_token)["amount_fils"]==44900
    assert sql("select count(*) from erp_private.saas_subscription_periods where company_id=:'c'::int;",{"c":stripe_company})=="1"
    print("M37_STRIPE_COMPLETE_LOCAL_LEDGER_EXACT_AMOUNT_AND_REPLAY_PASS")

if os.environ.get("M38_FOUNDER_TOTALS_TEST")=="1":
    totals=rpc("erp_saas_operations_overview",strong,{})
    assert totals["summary"]["active_complete"]==2
    assert totals["summary"]["active_standard"]==2
    assert totals["active_plan_value_fils"]==2*39900+2*44900, totals
    assert totals["recorded_paid_periods_fils"]==2*39900+2*44900, totals
    assert snapshot()["income_fils"]==124700 # Stripe settlement is not yet recorded in cash entries.
    print("M38_FOUNDER_PLAN_TOTALS_AND_CASH_SEPARATION_PASS")

if sql("select to_regclass('erp_private.launch_pilot_gate') is not null;")=="t":
    assert sql("select enabled::text||':'||launch_ends_before::text from erp_private.launch_pilot_gate;")=="false:2027-01-11"
    sql("update erp_private.registration_gate set enabled=true;")
    # Exercise both policy windows using disposable dates, independent of CI date.
    for offset,days in [(5,5),(0,14)]:
        sql("update erp_private.launch_pilot_gate set enabled=true,launch_ends_before=(statement_timestamp() at time zone 'Asia/Dubai')::date+:'offset'::int;",{"offset":offset})
        applicant=owner()
        token=login(applicant)
        assert rpc("erp_request_registration",token,details)=={"state":"pending"}
        req=rpc("erp_registration_queue",strong)[0]["request_id"]
        command={"p_request":req,"p_decision":"approved","p_reference":"CI automatic trial"}
        denied(lambda:rpc("erp_review_registration",token,command))
        approved=rpc("erp_review_registration",strong,command)
        assert rpc("erp_review_registration",strong,command)==approved
        c=approved["company_id"]
        ent=rpc("erp_my_subscription",token)
        assert ent["state"]=="complimentary" and ent["live_billing_eligible"] is False,ent
        assert sql("select count(*) from erp_private.founder_access_events where company_id=:'c'::int and ends_before-starts_on=:'days'::int;",{"c":c,"days":days})=="1"
        assert sql("select count(*) from erp_private.saas_subscription_periods where company_id=:'c'::int;",{"c":c})=="0"
        assert sql("select count(*) from erp_private.founder_cash_entries where company_id=:'c'::int;",{"c":c})=="0"
        assert sql("select erp_private.saas_entitlement(company_id,ends_before)->>'state' from erp_private.founder_access_events where company_id=:'c'::int;",{"c":c})=="unsubscribed"
    sql("update erp_private.launch_pilot_gate set enabled=false,launch_ends_before=date '2027-01-11'; update erp_private.registration_gate set enabled=false;")
    print("M44_LAUNCH_AND_14_DAY_TRIAL_NO_CHARGE_REPLAY_EXPIRY_PASS")

if os.environ.get("M52_STRIPE_STAGE_TEST")=="1":
    # The final M44 applicant is a distinct approved company with free access.
    # Exercise the hosted ledger contract with synthetic verified evidence only.
    def stage(action, payload):
        return call("/rest/v1/rpc/erp_stage_stripe_command",data={"p_action":action,"p_data":payload},admin=True)
    prepare={"user":applicant[0],"plan":"complete","price":"price_complete52"}
    denied(lambda:rpc("erp_stage_stripe_command",token,{"p_action":"prepare","p_data":prepare}))
    denied(lambda:rpc("erp_stage_stripe_command",None,{"p_action":"prepare","p_data":prepare}))
    denied(lambda:stage("prepare",{**prepare,"user":other[0]}))
    a=stage("prepare",prepare)
    assert a["company_id"]==c and a["amount_fils"]==44900
    assert stage("prepare",prepare)["attempt"]==a["attempt"]
    denied(lambda:stage("prepare",{**prepare,"plan":"standard","price":"price_standard52"}))
    stage("session",{"attempt":a["attempt"],"session":"cs_test_m52session"})
    assert stage("lookup",{"session":"cs_test_m52session"})["attempt"]==a["attempt"]
    payment={"attempt":a["attempt"],"event":"evt_m52paid","object":"in_m52paid","session":"cs_test_m52session","customer":"cus_m52","subscription":"sub_m52","price":"price_complete52","charge":"ch_m52paid","amount":44900,"currency":"aed","livemode":False,"start":str(today),"end":sql("select (:'d'::date+interval '1 month')::date;",{"d":str(today)})}
    denied(lambda:stage("payment",{**payment,"amount":39900}))
    denied(lambda:stage("payment",{**payment,"livemode":True}))
    denied(lambda:stage("payment",{**payment,"session":"cs_test_other"}))
    assert rpc("erp_my_subscription",token)["state"]=="complimentary"
    assert stage("payment",payment)["status"]=="recorded"
    assert stage("payment",payment)["status"]=="duplicate"
    assert stage("payment",{**payment,"event":"evt_m52replay"})["status"]=="recorded"
    ent=rpc("erp_my_subscription",token)
    assert ent["state"]=="active" and ent["plan_code"]=="complete" and ent["amount_fils"]==44900 and ent["live_billing_eligible"] is False,ent
    assert sql("select count(*) from erp_private.stage_stripe_receipts where company_id=:'c'::int;",{"c":c})=="1"
    assert sql("select count(*) from erp_private.saas_subscription_periods where company_id=:'c'::int;",{"c":c})=="1"
    assert call("/rest/v1/erp_company?select=id",token,method="GET")==[{"id":c}]
    stage("hold",{"attempt":a["attempt"],"event":"evt_m52refund","object":"ch_m52paid","reason":"refund_review"})
    assert rpc("erp_my_subscription",token)["state"]=="billing_review"
    print("M52_STAGE_STRIPE_AUTH_BINDING_EXACT_AMOUNT_REPLAY_AND_LIVE_LOCK_PASS")
