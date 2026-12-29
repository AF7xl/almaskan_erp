"""50-company ERP quality campaign. Disposable GitHub Actions/loopback only."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timedelta, timezone
from decimal import Decimal, ROUND_HALF_UP
import json
import os
from pathlib import Path
import re
import random
import sys
import time
import urllib.error
import urllib.request
import uuid
from urllib.parse import urlparse
import base64, hashlib, hmac, struct, secrets, subprocess


def check(actual, expected, label):
    if actual != expected:
        raise AssertionError(f"{label}: expected {expected!r}, actual {actual!r}")


def vat(net):
    return int((Decimal(net) * Decimal("0.05")).quantize(Decimal("1"), rounding=ROUND_HALF_UP))


def amounts(i, c, p, seed=None):
    if seed is None:
        qty = 5 + ((i + c + p) % 16)
        unit_cost = 40 + 4 * ((i + 2*c + p) % 12)
    else:
        # Stable per-case values regardless of concurrent scheduling.
        rng = random.Random(f"{seed}:{i}:{c}:{p}")
        qty = rng.randint(1, 125)
        unit_cost = 4 * rng.randint(5, 250)
    cost = qty * unit_cost * 100
    net = qty * (unit_cost * 5 // 4) * 100
    return qty, unit_cost, cost, net, vat(net)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class HTTPFailure(Exception):
    pass


class API:
    def __init__(self, cfg):
        p = urlparse(cfg["API_URL"])
        if (os.environ.get("GITHUB_ACTIONS") != "true" or
                os.environ.get("INFIT_DISPOSABLE_QA") != "1" or
                (p.scheme,p.hostname,p.port) not in (("http","localhost",54321),
                                                    ("http","127.0.0.1",54321))
                or p.username or p.password or p.path not in ("","/") or p.query or p.fragment):
            raise RuntimeError("REFUSED: disposable CI loopback only")
        self.url = cfg["API_URL"].rstrip("/")
        self.anon = cfg.get("ANON_KEY") or cfg.get("PUBLISHABLE_KEY")
        self.service = cfg.get("SERVICE_ROLE_KEY") or cfg.get("SECRET_KEY")
        assert self.anon and self.service

    def call(self, path, token=None, data=None, method="POST", admin=False):
        key = self.service if admin else self.anon
        req = urllib.request.Request(self.url+path, method=method,
            data=None if data is None else json.dumps(data).encode(),
            headers={"apikey":key, "Authorization":"Bearer "+(token or key),
                     "Content-Type":"application/json","Prefer":"return=representation"})
        try:
            with urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect()).open(req, timeout=45) as r:
                b = r.read()
                return json.loads(b) if b else None
        except urllib.error.HTTPError as e:
            try:
                code = json.loads(e.read(4096)).get("code","")
            except (ValueError, AttributeError):
                code = ""
            code = code if isinstance(code,str) and re.fullmatch(r"[A-Za-z0-9_]{1,40}",code) else "unknown"
            raise HTTPFailure(f"HTTP {e.code}, code {code}") from None

    def rpc(self,name,t,args=None):
        return self.call("/rest/v1/rpc/"+name,t,args or {})

    def owner(self, i):
        email=f"qa48-{i}-{uuid.uuid4().hex[:12]}@example.com"
        pwd=secrets.token_urlsafe(24)
        result=self.call("/auth/v1/admin/users",data={"email":email,"password":pwd,"email_confirm":True},admin=True)
        return result["id"],email,pwd

    def login(self,account):
        return self.call("/auth/v1/token?grant_type=password",data={"email":account[1],"password":account[2]})["access_token"]


def sql(query):
    subprocess.run(["docker","exec","-i","supabase_db_almaskan_erp_local","psql","-X","-qAt",
                    "-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1"],
                   input=query,text=True,check=True,timeout=30)


def mfa(api,t):
    f=api.call("/auth/v1/factors",t,{"factor_type":"totp","friendly_name":"QA operator"})
    s=f["totp"]["secret"]
    raw=base64.b32decode(s+"="*((8-len(s)%8)%8),casefold=True)
    challenge=api.call("/auth/v1/factors/"+f["id"]+"/challenge",t,{})
    digest=hmac.new(raw,struct.pack(">Q",int(time.time())//30),hashlib.sha1).digest()
    off=digest[-1]&15
    code=str((struct.unpack(">I",digest[off:off+4])[0]&0x7fffffff)%1000000).zfill(6)
    return api.call("/auth/v1/factors/"+f["id"]+"/verify",t,
                    {"challenge_id":challenge["id"],"code":code})["access_token"]


def tenant(api, account, company, i, customers, projects, day, peer, seed=None):
    counts=Counter()
    stage="login"
    location=None
    started=time.monotonic()
    try:
        t=api.login(account)
        foreign=api.login(peer)
        check(api.rpc("erp_my_subscription",t)["state"],"complimentary","pilot access")
        check(api.call("/rest/v1/erp_company?select=id",t,method="GET"),[{"id":company}],"tenant isolation")
        def add(table,payload):
            return api.call("/rest/v1/"+table,t,{"company_id":company,**payload})[0]
        def patch(table,id,values):
            rows=api.call("/rest/v1/"+table+"?id=eq."+str(id),t,values,method="PATCH")
            check(len(rows),1,"single update")
            return rows[0]
        def get(table,id,token=t):
            return api.call("/rest/v1/"+table+"?id=eq."+str(id),token,method="GET")
        def rpc(name,values):
            return api.rpc(name,t,values)
        stage="company profile"
        patch("erp_company",company,{"address":"Synthetic QA business address","trn":str(100000000000000+i)})
        stage="services"
        add("erp_services",{"name":"QA ceiling work","description":"Ceiling installation","unit":"SQM","rate_fils":10000})
        totals=Counter()
        for c in range(customers):
            location={"customer":c+1}
            stage="customer"
            cust=add("erp_customers",{"name":f"QA customer {c+1}"})
            counts["customers"]+=1
            balance=0
            for p in range(projects):
                location={"customer":c+1,"project":p+1}
                qty,unit,cost,net,tax=amounts(i,c,p,seed)
                gross=net+tax
                paid=gross//2
                exp=cost//2
                stage="project"
                proj=add("erp_projects",{"customer_id":cust["id"],"name":f"QA project {c+1}-{p+1}"})
                pid=proj["id"];counts["projects"]+=1
                stage="estimate"
                eid=str(uuid.uuid4())
                args={"p_company":company,"p_project":pid,"p_id":eid,"p_previous":None,
                      "p_subject":"QA estimate","p_markup":"25",
                      "p_lines":[{"description":"Ceiling works","quantity":str(qty),"unit":"SQM","section":"Ground floor",
                                  "material":str(unit-16),"labour":"8","transport":"4","subcontract":"4","other":"0"}]}
                e=rpc("erp_save_project_estimate",args)
                check(e["cost_fils"],cost,"estimate cost")
                check(e["selling_fils"],net,"estimate markup")
                check(e["category_fils"],[(unit-16)*qty*100,8*qty*100,4*qty*100,4*qty*100,0],"cost categories")
                counts["estimates"]+=1
                stage="quote conversion"
                conv={"p_company":company,"p_project":pid,"p_estimate":eid,"p_confirmed":True}
                qid=rpc("erp_convert_project_estimate",conv)
                quote=get("erp_quotes",qid)[0]
                check(quote["net_fils"],net,"quote net")
                if p==0:
                    check(rpc("erp_convert_project_estimate",conv),qid,"quote conversion replay")
                patch("erp_quotes",qid,{"status":"issued"})
                patch("erp_quotes",qid,{"status":"approved"})
                counts["quotes"]+=1
                stage="purchase order"
                lid=str(uuid.uuid4())
                lpo=rpc("erp_save_simple_lpo",{"p_company":company,"p_project":pid,"p_id":lid,"p_previous":None,
                    "p_direction":"received","p_quote":qid,"p_reference":f"QA-{c+1}-{p+1}","p_date":day,
                    "p_counterparty":"","p_description":"Ceiling work","p_net":net,"p_vat":tax,"p_cancel":False})
                check(lpo["id"],lid,"LPO identity")
                counts["purchase_orders"]+=1
                stage="tax invoice"
                invoice=add("erp_invoices",{"project_id":pid,"quote_id":qid,"kind":"tax_invoice",
                             "billing_mode":"full","subject":"QA tax invoice","supply_date":day})
                inv=patch("erp_invoices",invoice["id"],{"status":"issued"})
                check(inv["net_fils"],net,"invoice net")
                check(inv["vat_fils"],tax,"invoice VAT")
                counts["tax_invoices"]+=1
                stage="payment allocation"
                receipt=add("erp_receipts",{"customer_id":cust["id"],"received_date":day,"amount_fils":paid,"method":"cash"})
                add("erp_receipt_batches",{"receipt_id":receipt["id"],"inputs":[{"invoice_id":inv["id"],"amount_fils":paid}]})
                check(get("erp_invoice_balances",inv["id"])[0]["outstanding_fils"],gross-paid,"invoice balance")
                counts["receipts"]+=1
                stage="expense"
                expense=add("erp_expenses",{"kind":"material","expense_date":day,"supplier":"QA supplier",
                   "invoice_reference":f"QA-{c+1}-{p+1}","net_fils":exp,"vat_fils":vat(exp),
                   "allocation_inputs":[{"project_id":pid,"net_fils":exp}]})
                check(expense["gross_fils"],exp+vat(exp),"expense gross")
                counts["expenses"]+=1
                stage="cross-company isolation"
                for table,record in (("erp_customers",cust),("erp_projects",proj),("erp_quotes",quote),
                                     ("erp_invoices",inv),("erp_receipts",receipt),("erp_expenses",expense)):
                    check(get(table,record["id"],foreign),[],"foreign read "+table)
                    counts["isolation_checks"]+=1
                if seed is not None:
                    # Known synthetic records: cross-company write must affect no rows.
                    for method, data in (("PATCH", {"name":"Unauthorized synthetic change"}), ("DELETE", None)):
                        try:
                            changed=api.call("/rest/v1/erp_customers?id=eq."+str(cust["id"]),
                                             foreign,data,method=method)
                            check(changed,[],"foreign write affected rows")
                        except HTTPFailure as exc:
                            if not str(exc).startswith("HTTP 403,"):
                                raise
                        counts["isolation_write_checks"]+=1
                    check(get("erp_customers",cust["id"])[0]["name"],cust["name"],"foreign write changed owner record")
                balance+=gross-paid
                totals.update(net=net,vat=tax,outstanding=gross-paid,material=exp+vat(exp))
            stage="statement"
            st=rpc("erp_statement",{"p_company":company,"p_customer":cust["id"],"p_project":None,"p_start":day,"p_end":day})
            check(st["closing_fils"],balance,"customer statement closing")
            counts["statements"]+=1
        stage="financial report"
        r=rpc("erp_financial_report",{"p_company":company,"p_start":day,"p_end":day})
        check(r["current"]["outstanding_fils"],totals["outstanding"],"company outstanding")
        check(sum(x["billed_net_fils"] for x in r["projects"]),totals["net"],"company billed net")
        counts["financial_reports"]+=1
        stage="e-invoice protected registers"
        for register in ("incoming","outgoing","credit","payables"):
            rpc("erp_session_live_register",{"p_company":company,"p_register":register})
            counts["einvoice_register_checks"]+=1
        return {"tenant":i,"status":"pass","counts":dict(counts),"seconds":round(time.monotonic()-started,1)}
    except Exception as e:
        # No raw HTTP body, credentials or exception traceback in artifact.
        detail=str(e)[:300] if isinstance(e,(AssertionError,HTTPFailure)) else type(e).__name__
        return {"tenant":i,"status":"fail","stage":stage,"location":location,"detail":detail,
                "counts":dict(counts),"seconds":round(time.monotonic()-started,1)}


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--users",type=int,required=True)
    parser.add_argument("--customers",type=int,required=True)
    parser.add_argument("--projects",type=int,required=True)
    parser.add_argument("--workers",type=int,default=10)
    parser.add_argument("--report",required=True)
    parser.add_argument("--seed",type=int,default=None,help="Reproducible synthetic amounts and cross-company write checks")
    opt=parser.parse_args()
    assert 2<=opt.users<=50 and 1<=opt.customers<=10 and 1<=opt.projects<=10 and 1<=opt.workers<=10
    api=API(json.load(sys.stdin))
    result={"requested":{"users":opt.users,"customers_per_user":opt.customers,"projects_per_customer":opt.projects,
                         "workers":opt.workers,"seed":opt.seed},"tenants":[],"provisioned":0,"status":"running"}
    path=Path(opt.report)
    def save():
        agg=Counter()
        for row in result["tenants"]: agg.update(row["counts"])
        result["totals"]=dict(agg)
        path.write_text(json.dumps(result,indent=2)+"\n")
    save()
    try:
        op=api.owner(0)
        sql("insert into erp_private.saas_operators(user_id) values('"+str(uuid.UUID(op[0]))+"');"
            "update erp_private.registration_gate set enabled=true;"
            "update erp_private.launch_pilot_gate set enabled=true;")
        strong=mfa(api,api.login(op))
        accounts=[]
        for i in range(1,opt.users+1):
            a=api.owner(i);t=api.login(a)
            name=f"QA48 company {i:02}"
            check(api.rpc("erp_request_registration",t,{"p_legal":name,"p_short":f"QA{i:02}","p_name":"Synthetic owner"}),{"state":"pending"},"registration")
            accounts.append((a,name))
        q=api.rpc("erp_registration_queue",strong)
        ids={row["legal_name"]:row["request_id"] for row in q}
        companies=[]
        for a,name in accounts:
            review=api.rpc("erp_review_registration",strong,{"p_request":ids[name],"p_decision":"approved","p_reference":"QA pilot approval"})
            check(review["state"],"approved","operator approval")
            companies.append(review["company_id"])
            result["provisioned"]+=1
            save()
        check(len(set(companies)),opt.users,"distinct companies")
        day=(datetime.now(timezone.utc)+timedelta(hours=4)).date().isoformat()
        with ThreadPoolExecutor(max_workers=opt.workers) as pool:
            futures=[pool.submit(tenant,api,a,companies[j],j+1,opt.customers,opt.projects,day,
                                 accounts[(j+1)%opt.users][0],opt.seed) for j,(a,_) in enumerate(accounts)]
            for f in as_completed(futures):
                row=f.result();result["tenants"].append(row);save()
                print(json.dumps(row),flush=True)
        # All identities on the same database: independent simultaneous read burst.
        tokens=[api.login(a) for a,_ in accounts]
        with ThreadPoolExecutor(max_workers=opt.users) as pool:
            reads=[pool.submit(api.call,"/rest/v1/erp_company?select=id",t,None,"GET") for t in tokens]
            for j,f in enumerate(reads): check(f.result(),[{"id":companies[j]}],"concurrent read isolation")
        result["parallel_read_checks"]=opt.users
        result["status"]="pass" if all(r["status"]=="pass" for r in result["tenants"]) else "fail"
    except Exception as e:
        result["status"]="blocked"
        result["blocker"]=str(e)[:300] if isinstance(e,(AssertionError,HTTPFailure)) else type(e).__name__
    finally:
        save()
        print(json.dumps({k:v for k,v in result.items() if k!="tenants"}),flush=True)
    return 0 if result["status"]=="pass" else 1


if __name__=="__main__":
    raise SystemExit(main())
