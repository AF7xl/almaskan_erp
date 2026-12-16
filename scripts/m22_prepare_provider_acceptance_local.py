"""Create one synthetic tenant for actual Stripe sandbox acceptance.

Run only after starting the disposable local Supabase stack and applying
scripts/m22_stripe_to_erp_local.sql. Does not connect to hosted Supabase.
The operator must supply a dedicated sandbox customer/subscription/price,
which are verified independently before the local binding is created.
"""
import argparse
import json
import os
import secrets
import subprocess
import urllib.request
import uuid
from m22_stripe_sandbox import provider_client,test_key,identifier,check_customer,validate_price,bound_subscription
from m22_stripe_to_erp_local import local_stack

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):
        return None

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--local-status",required=True)
    parser.add_argument("--request",required=True,help="Stable UUID for this synthetic fixture")
    args=parser.parse_args()
    request=str(uuid.UUID(args.request))
    with open(args.local_status,encoding="utf-8") as f:
        cfg=json.load(f)
    db=local_stack(cfg)
    import stripe
    api=provider_client(stripe,test_key(os.environ.get("STRIPE_TEST_SECRET_KEY")))
    customer=identifier(os.environ.get("STRIPE_TEST_CUSTOMER_ID"),"cus_")
    subscription=identifier(os.environ.get("STRIPE_TEST_SUBSCRIPTION_ID"),"sub_")
    price=identifier(os.environ.get("STRIPE_TEST_PRICE_ID"),"price_")
    check_customer(api.Customer.retrieve(customer),customer)
    validate_price(api.Price.retrieve(price),price)
    bound_subscription(api,customer,subscription,price)
    key=cfg.get("SERVICE_ROLE_KEY") or cfg.get("SECRET_KEY")
    if not key:
        raise ValueError("Local Auth admin key required")
    opener=urllib.request.build_opener(urllib.request.ProxyHandler({}),NoRedirect())
    def sql(query,params):
        argv=db[:]
        for name,value in params.items():
            argv.extend(["-v",f"{name}={value}"])
        result=subprocess.run(argv,input=query,text=True,capture_output=True,timeout=30)
        if result.returncode:
            raise ValueError("Local fixture database operation failed")
        return result.stdout.strip()
    prior=sql("select company_id from erp_private.stripe_test_bindings where customer_id=:'customer' and subscription_id=:'subscription' and price_id=:'price';",dict(customer=customer,subscription=subscription,price=price))
    if prior:
        print(json.dumps({"company_id":int(prior),"reused":True}))
        return
    # Unique, synthetic identity. A failed provisioning can leave an unused
    # local test Auth user; discard the disposable stack after testing.
    email="m22-"+request+"@example.com"
    req=urllib.request.Request(cfg["API_URL"].rstrip("/")+"/auth/v1/admin/users",
        data=json.dumps({"email":email,"password":secrets.token_urlsafe(32),"email_confirm":True}).encode(),
        headers={"apikey":key,"Authorization":"Bearer "+key,"Content-Type":"application/json"},
        method="POST")
    with opener.open(req,timeout=20) as response:
        user=str(uuid.UUID(json.load(response)["id"]))
    company=sql("""begin;
select erp_private.provision_erp_tenant(:'request'::uuid,:'owner'::uuid,
  'M22 Synthetic Stripe Acceptance','M22 test','Synthetic owner') as cid \gset
insert into erp_private.stripe_test_bindings values
  (:cid,:'customer',:'subscription',:'price');
select :cid;
commit;""",dict(request=request,owner=user,customer=customer,subscription=subscription,price=price))
    print(json.dumps({"company_id":int(company),"reused":False}))

if __name__=="__main__":
    try:
        main()
    except Exception:
        raise SystemExit("Local fixture setup refused or failed. Check disposable stack and dedicated test binding locally; no hosted writes attempted.")
