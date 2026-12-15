"""SME estimate and order acceptance; disposable local CI only."""
import json
import secrets
import sys
import time
import urllib.error
import urllib.request
import uuid
from urllib.parse import urlparse

cfg = json.load(sys.stdin)
url = cfg["API_URL"].rstrip("/")
parsed = urlparse(url)
if (parsed.scheme != "http" or parsed.hostname not in ("127.0.0.1", "localhost")
        or parsed.port != 54321 or parsed.username or parsed.password
        or parsed.path or parsed.query or parsed.fragment):
    raise SystemExit("REFUSED: requires disposable local API")
anon = cfg.get("ANON_KEY") or cfg.get("PUBLISHABLE_KEY")
service = cfg.get("SERVICE_ROLE_KEY") or cfg.get("SECRET_KEY")
if not anon or not service:
    raise SystemExit("Local keys unavailable")

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None

opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())

class ApiError(Exception):
    def __init__(self, status):
        self.status = status
        super().__init__(f"HTTP {status}")

def request(path, method="POST", data=None, token=None, admin=False):
    key = service if admin else anon
    req = urllib.request.Request(url + path, method=method,
        data=None if data is None else json.dumps(data).encode(),
        headers={"apikey": key, "Authorization": "Bearer " + (token or key),
                 "Content-Type": "application/json", "Prefer": "return=representation"})
    try:
        with opener.open(req, timeout=20) as response:
            raw = response.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as exc:
        # Only synthetic disposable CI response; include SQLSTATE for diagnosis.
        raw = exc.read(4096)
        try:
            detail = json.loads(raw)
            print("Local HTTP rejection:", exc.code, detail.get("code"), detail.get("message"))
        except (ValueError, AttributeError):
            pass
        raise ApiError(exc.code) from None

def deny(fn, statuses=(401, 403)):
    try:
        fn()
    except ApiError as exc:
        assert exc.status in statuses, exc
        return
    raise AssertionError("Unauthorized request accepted")

def provision(company):
    email = f"ci-sme-http-{uuid.uuid4().hex}@example.com"
    password = secrets.token_urlsafe(24)
    uid = request("/auth/v1/admin/users", data={"email": email, "password": password,
                  "email_confirm": True}, admin=True)["id"]
    request("/rest/v1/erp_members", data={"user_id": uid, "company_id": 1,
                "display_name": "Synthetic SME administrator", "role": "admin"}, admin=True)
    request("/rest/v1/erp_company_access", data={"user_id": uid, "company_id": company}, admin=True)
    token = request("/auth/v1/token?grant_type=password", data={"email": email,
                    "password": password})["access_token"]
    return uid, token


def add(table, payload, token):
    return request("/rest/v1/" + table, data=payload, token=token)[0]

def get(table, query, token):
    return request("/rest/v1/" + table + "?" + query, method="GET", token=token)

def rpc(name, args, token=None, admin=False):
    return request("/rest/v1/rpc/" + name, data=args, token=token, admin=admin)

a_id, a = provision(1)
b_id, b = provision(2)
customer = add("erp_customers", {"company_id":1,"name":"CI SME customer"}, a)
project = add("erp_projects", {"company_id":1,"customer_id":customer["id"],"name":"CI SME project"}, a)
second = add("erp_projects", {"company_id":1,"customer_id":customer["id"],"name":"CI SME second project"}, a)
pid = project["id"]
eid = str(uuid.uuid4())
line = {"description":"Ceiling installation","quantity":"100","unit":"SQM","section":"Ground floor","material":"22.00","labour":"12.00","transport":"3.00","subcontract":"5.00","other":"0"}
args = {"p_company":1,"p_project":pid,"p_id":eid,"p_previous":None,"p_subject":"CI estimate","p_markup":"20","p_lines":[line]}
for attempt in range(15):
    try:
        e = rpc("erp_save_project_estimate", args, a)
        break
    except ApiError as exc:
        if exc.status != 404 or attempt == 14:
            raise
        time.sleep(1)
assert e["id"] == eid and e["created_by"] == a_id and e["revision"] == 1
assert e["category_fils"] == [220000,120000,30000,50000,0]
assert e["cost_fils"] == 420000 and e["selling_fils"] == 504000
assert rpc("erp_save_project_estimate", args, a) == e
assert e["section_headers"] == [{"before":0,"text":"Ground floor"}]
assert set(e["quote_lines"][0]) == {"description","quantity","unit","rate"}
assert not get("erp_project_estimates","id=eq."+eid,b)
deny(lambda: rpc("erp_save_project_estimate",args,b))
deny(lambda: rpc("erp_save_project_estimate",args,admin=True),(401,403,404))
deny(lambda: rpc("erp_save_project_estimate",args),(401,403,404))
deny(lambda: rpc("erp_save_project_estimate",{**args,"p_subject":"changed"},a),(400,))
deny(lambda: rpc("erp_save_project_estimate",{**args,"p_company":2,"p_id":str(uuid.uuid4())},b))
deny(lambda: rpc("erp_save_project_estimate",{**args,"p_id":str(uuid.uuid4()),"p_lines":[{**line,"material":"-1"}]},a),(400,))
deny(lambda: request("/rest/v1/erp_project_estimates?id=eq."+eid,method="PATCH",data={"cost_fils":0},token=a),(401,403,404))
rev = rpc("erp_save_project_estimate",{**args,"p_id":str(uuid.uuid4()),"p_previous":eid,"p_markup":"25"},a)
assert rev["revision"]==2 and rev["selling_fils"]==525000
deny(lambda: rpc("erp_save_project_estimate",{**args,"p_id":str(uuid.uuid4()),"p_previous":eid},a),(400,))
conv={"p_company":1,"p_project":pid,"p_estimate":rev["id"],"p_confirmed":True}
deny(lambda: rpc("erp_convert_project_estimate",conv,b))
deny(lambda: rpc("erp_convert_project_estimate",{**conv,"p_confirmed":False},a))
deny(lambda: rpc("erp_convert_project_estimate",{**conv,"p_project":second["id"]},a))
qid=rpc("erp_convert_project_estimate",conv,a)
assert rpc("erp_convert_project_estimate",conv,a)==qid
q=get("erp_quotes","id=eq."+qid,a)[0]
assert q["status"]=="draft" and q["net_fils"]==525000 and q["section_headers"]==e["section_headers"]
assert "material" not in q["lines"][0] and "labour" not in q["lines"][0]
assert get("erp_estimate_quote_links","estimate_id=eq."+rev["id"],a)[0]["quote_id"]==qid
assert not get("erp_estimate_quote_links","estimate_id=eq."+rev["id"],b)
# Designer preferences are company-scoped; issuing captures immutable values.
pref={"company_id":1,"kind":"quotation","preset":"modern","accent":2183033,"revision":1}
add("erp_document_designs",pref,a)
deny(lambda:add("erp_document_designs",{**pref,"company_id":1,"kind":"invoice"},b))
deny(lambda:add("erp_document_designs",{**pref,"kind":"invoice","accent":16777215},a),(400,))
assert not get("erp_document_designs","company_id=eq.1",b)
assert not get("erp_document_design_snapshots","document_id=eq."+qid,a)
deny(lambda:add("erp_document_design_snapshots",{"company_id":1,"kind":"quotation","document_id":qid,"design":{}},a),(401,403,404))
# LPOs are informational orders, not billing events.
request("/rest/v1/erp_quotes?id=eq."+qid,method="PATCH",data={"status":"issued"},token=a)
request("/rest/v1/erp_quotes?id=eq."+qid,method="PATCH",data={"status":"approved"},token=a)
snap=get("erp_document_design_snapshots","document_id=eq."+qid,a)[0]
assert snap["design"]=={"version":1,"preset":"modern","accent":2183033}
assert not get("erp_document_design_snapshots","document_id=eq."+qid,b)
deny(lambda:request("/rest/v1/erp_document_design_snapshots?document_id=eq."+qid,method="PATCH",data={"design":{}},token=a),(401,403,404))
deny(lambda:request("/rest/v1/erp_document_designs?company_id=eq.1&kind=eq.quotation",method="PATCH",data={"preset":"minimal","revision":1},token=a),(400,))
assert request("/rest/v1/erp_document_designs?company_id=eq.1&kind=eq.quotation&revision=eq.1",method="PATCH",data={"preset":"minimal","accent":3355443,"revision":2},token=a)[0]["revision"]==2
assert get("erp_document_design_snapshots","document_id=eq."+qid,a)[0]==snap
lid=str(uuid.uuid4())
lpo={"p_company":1,"p_project":pid,"p_id":lid,"p_previous":None,"p_direction":"received","p_quote":qid,"p_reference":"CI-CUSTOMER-001","p_date":"2026-12-15","p_counterparty":"","p_description":"Approved ceiling works","p_net":525000,"p_vat":26250,"p_cancel":False}
received=rpc("erp_save_simple_lpo",lpo,a)
assert received["id"]==lid and received["counterparty"]=="CI SME customer" and received["revision"]==1
assert rpc("erp_save_simple_lpo",lpo,a)==received
deny(lambda: rpc("erp_save_simple_lpo",lpo,b))
deny(lambda: rpc("erp_save_simple_lpo",lpo,admin=True),(401,403,404))
deny(lambda: rpc("erp_save_simple_lpo",{**lpo,"p_id":str(uuid.uuid4())},a),(400,))
deny(lambda: rpc("erp_save_simple_lpo",{**lpo,"p_id":str(uuid.uuid4()),"p_reference":"CI-CUSTOMER-002","p_net":525001},a),(400,))
deny(lambda: rpc("erp_save_simple_lpo",{**lpo,"p_project":second["id"],"p_id":str(uuid.uuid4())},a))
revised=rpc("erp_save_simple_lpo",{**lpo,"p_id":str(uuid.uuid4()),"p_previous":lid,"p_description":"Updated scope reference"},a)
assert revised["revision"]==2
supplier={**lpo,"p_id":str(uuid.uuid4()),"p_direction":"issued","p_quote":None,"p_reference":"","p_counterparty":"CI Supplier","p_description":"Supply materials","p_net":10000,"p_vat":500,"p_items":[{"description":"Gypsum board","quantity":"5","unit":"NOS","rate":"20.00"}]}
issued=rpc("erp_save_simple_lpo",supplier,a)
assert issued["reference"]=="LPO-2026-0001"
assert issued["items"][0]["amount_fils"]==10000
assert get("erp_document_design_snapshots","document_id=eq."+issued["id"],a)[0]["design"]=={"version":1,"preset":"classic","accent":12920103}
assert not get("erp_document_design_snapshots","document_id=eq."+lid,a)
print("M20A_ISSUANCE_DESIGN_SNAPSHOT_PASS")
deny(lambda: rpc("erp_save_simple_lpo",{**supplier,"p_id":str(uuid.uuid4()),"p_net":10001},a),(400,))
deny(lambda: rpc("erp_save_simple_lpo",{**supplier,"p_id":str(uuid.uuid4()),"p_items":[]},a),(400,))
assert rpc("erp_save_simple_lpo",supplier,a)==issued
assert rpc("erp_save_simple_lpo",{**supplier,"p_id":str(uuid.uuid4())},a)["reference"]=="LPO-2026-0002"
expense=add("erp_expenses",{"company_id":1,"kind":"material","expense_date":"2026-12-15","supplier":"CI Supplier","invoice_reference":"CI-LPO-"+uuid.uuid4().hex,"net_fils":6000,"vat_fils":300,"allocation_inputs":[{"project_id":pid,"net_fils":6000}]},a)
match={"p_company":1,"p_project":pid,"p_id":str(uuid.uuid4()),"p_lpo":issued["id"],"p_expense":expense["id"],"p_version":expense["version"],"p_confirmed":True}
deny(lambda:rpc("erp_match_lpo_expense",match,b))
deny(lambda:rpc("erp_match_lpo_expense",{**match,"p_confirmed":False},a))
deny(lambda:rpc("erp_match_lpo_expense",{**match,"p_version":expense["version"]+1},a),(400,))
linked=rpc("erp_match_lpo_expense",match,a)
assert linked["matched_net_fils"]==6000 and rpc("erp_match_lpo_expense",match,a)==linked
deny(lambda:rpc("erp_match_lpo_expense",{**match,"p_id":str(uuid.uuid4())},a),(400,))
assert not get("erp_lpo_expense_matches","id=eq."+linked["id"],b)
assert get("erp_expenses","id=eq."+expense["id"],a)[0]["net_fils"]==6000

# A new supplier-order revision must not reset its matched allowance.
revision_args={**supplier,"p_id":str(uuid.uuid4()),"p_previous":issued["id"],"p_reference":issued["reference"]}
deny(lambda:rpc("erp_save_simple_lpo",{**revision_args,"p_counterparty":"Different supplier"},a),(400,))
deny(lambda:rpc("erp_save_simple_lpo",{**revision_args,"p_net":5000,"p_vat":250,"p_items":[{"description":"Gypsum board","quantity":"5","unit":"NOS","rate":"10.00"}]},a),(400,))
order_revision=rpc("erp_save_simple_lpo",revision_args,a)
assert order_revision["revision"]==2
extra_expense=add("erp_expenses",{"company_id":1,"kind":"material","expense_date":"2026-12-15","supplier":"CI Supplier","invoice_reference":"CI-LPO-"+uuid.uuid4().hex,"net_fils":5000,"vat_fils":250,"allocation_inputs":[{"project_id":pid,"net_fils":5000}]},a)
deny(lambda:rpc("erp_match_lpo_expense",{**match,"p_id":str(uuid.uuid4()),"p_lpo":order_revision["id"],"p_expense":extra_expense["id"],"p_version":extra_expense["version"]},a),(400,))
print("LPO_REVISION_MATCH_LIMIT_PASS")

cancelled=rpc("erp_save_simple_lpo",{**supplier,"p_id":str(uuid.uuid4()),"p_previous":order_revision["id"],"p_reference":issued["reference"],"p_cancel":True},a)
assert cancelled["status"]=="cancelled" and cancelled["revision"]==3
assert not get("erp_project_lpos","project_id=eq."+pid,b)
deny(lambda: request("/rest/v1/erp_project_lpos?id=eq."+lid,method="PATCH",data={"net_fils":0},token=a),(401,403,404))
assert not get("erp_invoices","project_id=eq."+pid,a)
assert get("erp_quotes","id=eq."+qid,a)[0]["net_fils"]==525000
print("M20_SIMPLE_LPO_REGISTER_HTTP_PASS")
# Test receipt and invoice design capture after the existing no-billing check.
add("erp_document_designs",{"company_id":1,"kind":"invoice","preset":"corporate","accent":2316619,"revision":1},a)
draft=add("erp_invoices",{"company_id":1,"project_id":pid,"quote_id":qid,"kind":"invoice","billing_mode":"full","subject":"CI design invoice"},a)
assert not get("erp_document_design_snapshots","document_id=eq."+draft["id"],a)
invoice=request("/rest/v1/erp_invoices?id=eq."+draft["id"],method="PATCH",data={"status":"issued"},token=a)[0]
assert get("erp_document_design_snapshots","document_id=eq."+invoice["id"],a)[0]["design"]=={"version":1,"preset":"corporate","accent":2316619}
assert invoice["net_fils"]==525000
add("erp_document_designs",{"company_id":1,"kind":"receipt","preset":"minimal","accent":3355443,"revision":1},a)
receipt=add("erp_receipts",{"company_id":1,"customer_id":customer["id"],"received_date":"2026-12-15","amount_fils":10000,"method":"cash"},a)
assert get("erp_document_design_snapshots","document_id=eq."+receipt["id"],a)[0]["design"]=={"version":1,"preset":"minimal","accent":3355443}
assert not get("erp_document_design_snapshots","document_id=eq."+receipt["id"],b)
assert receipt["amount_fils"]==10000
print("M20A_INVOICE_RECEIPT_DESIGN_PASS")
# Expanded brand palette works with existing revision and tenant protections.
expanded=request("/rest/v1/erp_document_designs?company_id=eq.1&kind=eq.quotation&revision=eq.2",method="PATCH",data={"accent":7419530,"revision":3},token=a)[0]
assert expanded["accent"]==7419530
assert get("erp_document_design_snapshots","document_id=eq."+qid,a)[0]==snap
deny(lambda:request("/rest/v1/erp_document_designs?company_id=eq.1&kind=eq.quotation&revision=eq.3",method="PATCH",data={"accent":16777215,"revision":4},token=a),(400,))
print("M20A_EXPANDED_PALETTE_PASS")

# Upload a real bounded PNG using the private Storage API, never a public URL.
import base64
banner=base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAlgAAABkAQAAAAByOnOOAAAAHklEQVR42u3BMQEAAADCoPVPbQwfoAAAAAAAAAB4GB2wAAHeyYHiAAAAAElFTkSuQmCC")
header_path="1/letterhead/"+str(uuid.uuid4())+".png"
def header_request(path, token, method="GET", body=None):
    req=urllib.request.Request(url+"/storage/v1/object/"+path,method=method,data=body,
      headers={"apikey":anon,"Authorization":"Bearer "+token,"Content-Type":"image/png","x-upsert":"false"})
    try:
        with opener.open(req,timeout=20) as response:
            return response.read()
    except urllib.error.HTTPError as exc:
        raise ApiError(exc.code) from None
deny(lambda:header_request("erp-company-assets/"+header_path,b,"POST",banner),(400,401,403,404))
header_request("erp-company-assets/"+header_path,a,"POST",banner)
assert header_request("authenticated/erp-company-assets/"+header_path,a)==banner
deny(lambda:header_request("authenticated/erp-company-assets/"+header_path,b),(400,401,403,404))
deny(lambda:header_request("erp-company-assets/"+header_path,a,"PUT",banner),(400,401,403,404,409))
deny(lambda:request("/rest/v1/erp_document_designs?company_id=eq.1&kind=eq.quotation&revision=eq.3",method="PATCH",data={"letterhead_path":"2/letterhead/"+str(uuid.uuid4())+".png","revision":4},token=a),(400,))
deny(lambda:request("/rest/v1/erp_document_designs?company_id=eq.1&kind=eq.quotation&revision=eq.3",method="PATCH",data={"letterhead_path":"1/letterhead/"+str(uuid.uuid4())+".png","revision":4},token=a),(400,))
assert request("/rest/v1/erp_document_designs?company_id=eq.1&kind=eq.quotation&revision=eq.3",method="PATCH",data={"letterhead_path":header_path,"revision":4},token=a)[0]["letterhead_path"]==header_path
new_quote=add("erp_quotes",{"company_id":1,"project_id":pid,"kind":"quotation","subject":"CI header test","lines":[{"description":"Test","quantity":"1","unit":"SQM","rate":"100"}]},a)
request("/rest/v1/erp_quotes?id=eq."+new_quote["id"],method="PATCH",data={"status":"issued"},token=a)
header_snap=get("erp_document_design_snapshots","document_id=eq."+new_quote["id"],a)[0]
assert header_snap["design"]["letterhead_path"]==header_path
request("/rest/v1/erp_document_designs?company_id=eq.1&kind=eq.quotation&revision=eq.4",method="PATCH",data={"letterhead_path":None,"revision":5},token=a)
assert get("erp_document_design_snapshots","document_id=eq."+new_quote["id"],a)[0]==header_snap
assert get("erp_document_design_snapshots","document_id=eq."+qid,a)[0]==snap
print("M20A_LETTERHEAD_IMMUTABILITY_PASS")




# Company-wide reusable cost templates; estimates copy, not reference, rates.
tid=str(uuid.uuid4())
rates={k:line[k] for k in ("material","labour","transport","subcontract","other")}
tpl={"p_company":1,"p_id":tid,"p_version":0,"p_name":"Gypsum ceiling","p_description":line["description"],"p_unit":"SQM","p_rates":rates,"p_archive":False}
t=rpc("erp_save_cost_template",tpl,a)
assert t["version"]==1 and t["material_fils"]==2200 and t["labour_fils"]==1200
assert rpc("erp_save_cost_template",tpl,a)==t
assert not get("erp_cost_templates","id=eq."+tid,b)
deny(lambda:rpc("erp_save_cost_template",tpl,b))
deny(lambda:rpc("erp_save_cost_template",{**tpl,"p_company":2},b))
deny(lambda:rpc("erp_save_cost_template",tpl,admin=True),(401,403,404))
deny(lambda:rpc("erp_save_cost_template",tpl),(401,403,404))
deny(lambda:request("/rest/v1/erp_cost_templates?id=eq."+tid,method="PATCH",data={"material_fils":1},token=a),(401,403,404))
deny(lambda:rpc("erp_save_cost_template",{**tpl,"p_id":str(uuid.uuid4()),"p_rates":{**rates,"material":"-1"}},a),(400,))
deny(lambda:rpc("erp_save_cost_template",{**tpl,"p_id":str(uuid.uuid4()),"p_rates":{k:"0" for k in rates}},a),(400,))
deny(lambda:rpc("erp_save_cost_template",{**tpl,"p_id":str(uuid.uuid4())},a),(409,400))
updated=rpc("erp_save_cost_template",{**tpl,"p_version":1,"p_rates":{**rates,"material":"25.00"}},a)
assert updated["version"]==2 and updated["material_fils"]==2500
assert get("erp_project_estimates","id=eq."+eid,a)[0]["cost_fils"]==420000
assert get("erp_quotes","id=eq."+qid,a)[0]["net_fils"]==525000
deny(lambda:rpc("erp_save_cost_template",{**tpl,"p_version":1,"p_name":"Stale change"},a),(400,))
archive={**tpl,"p_version":2,"p_rates":{**rates,"material":"25.00"},"p_archive":True}
archived=rpc("erp_save_cost_template",archive,a)
assert archived["archived"] and archived["version"]==3
assert rpc("erp_save_cost_template",archive,a)==archived
assert not get("erp_cost_templates","id=eq."+tid+"&archived=eq.false",a)
print("M19_REUSABLE_COST_TEMPLATES_HTTP_PASS")

# Managed wording must remain company scoped and not edit issued documents.
word=add("erp_document_wording_options",{"company_id":1,"kind":"quotation_subject","value":"CI reusable subject"},a)
wid=word["id"]
assert get("erp_document_wording_options","id=eq."+wid,a)[0]["value"]=="CI reusable subject"
assert not get("erp_document_wording_options","id=eq."+wid,b)
deny(lambda:add("erp_document_wording_options",{"company_id":1,"kind":"quotation_subject","value":"Cross tenant"},b))
deny(lambda:add("erp_document_wording_options",{"company_id":1,"kind":"unsupported","value":"Invalid"},a),(400,))
deny(lambda:add("erp_document_wording_options",{"company_id":1,"kind":"quotation_subject","value":"ci reusable subject"},a),(409,))
deny(lambda:request("/rest/v1/erp_document_wording_options?id=eq."+wid,method="PATCH",data={"company_id":2},token=a),(401,403))
assert not request("/rest/v1/erp_document_wording_options?id=eq."+wid,method="PATCH",data={"value":"Foreign change"},token=b)
assert not request("/rest/v1/erp_document_wording_options?id=eq."+wid,method="DELETE",token=b)
assert request("/rest/v1/erp_document_wording_options?id=eq."+wid,method="PATCH",data={"value":"Revised wording"},token=a)[0]["value"]=="Revised wording"
assert request("/rest/v1/erp_document_wording_options?id=eq."+wid,method="DELETE",token=a)[0]["id"]==wid
assert not get("erp_document_wording_options","id=eq."+wid,a)
assert get("erp_quotes","id=eq."+qid,a)[0]["net_fils"]==525000
print("MANAGED_DOCUMENT_WORDING_HTTP_PASS")

# Large-register acceptance: 1,005 synthetic expense records, across six
# paginated reads, with financial report reconciliation and tenant isolation.
# Local-only guard at the top of this script protects hosted records.
marker="CI-M20B-"+uuid.uuid4().hex
day="2026-12-15"
report_args={"p_company":1,"p_start":day,"p_end":day}
baseline=rpc("erp_financial_report",report_args,a)["period"]
bulk=[{"id":str(uuid.uuid4()),"company_id":1,"kind":"admin","expense_date":day,"description":marker+"-"+str(i),"net_fils":10001+i,"vat_fils":0} for i in range(1005)]
t0=time.monotonic()
for start in range(0,len(bulk),100):
    batch=bulk[start:start+100]
    saved_rows=request("/rest/v1/erp_expenses?select=id",data=batch,token=a)
    assert len(saved_rows)==len(batch)
expected={r["id"]:r["net_fils"] for r in bulk}
actual={}
for offset in range(0,len(bulk)+200,200):
    page=get("erp_expenses","company_id=eq.1&description=like."+marker+"-*&select=id,net_fils,gross_fils&order=id&offset="+str(offset)+"&limit=200",a)
    for row in page:
        assert row["id"] not in actual
        assert row["net_fils"]==row["gross_fils"]
        actual[row["id"]]=row["net_fils"]
    if len(page)<200:break
assert actual==expected
assert not get("erp_expenses","company_id=eq.1&description=like."+marker+"-*&select=id",b)
after=rpc("erp_financial_report",report_args,a)["period"]
expected_total=sum(expected.values())
assert after["expense_gross_fils"]-baseline["expense_gross_fils"]==expected_total
assert after["admin_cost_fils"]-baseline["admin_cost_fils"]==expected_total
print("M20B_LARGE_EXPENSE_REGISTER_PASS",len(actual),"rows, reconciled integer fils, elapsed",round(time.monotonic()-t0,2),"seconds")



request("/rest/v1/erp_members?user_id=eq."+a_id,method="PATCH",data={"active":False},admin=True)
deny(lambda: rpc("erp_save_project_estimate",args,a))
deny(lambda:rpc("erp_save_cost_template",tpl,a))
assert not get("erp_cost_templates","id=eq."+tid,a)
assert not get("erp_project_estimates","id=eq."+eid,a)
request("/rest/v1/erp_members?user_id=eq."+a_id,method="PATCH",data={"active":True},admin=True)
# M18: active session can access core ERP, but the same signed token
# must lose access immediately after its session is revoked.
assert get("erp_members","user_id=eq."+a_id,a)
assert get("erp_company_access","company_id=eq.1",a)
assert get("erp_customers","id=eq."+customer["id"],a)
assert get("erp_quotes","id=eq."+qid,a)
assert header_request("authenticated/erp-company-assets/"+header_path,a)==banner
request("/auth/v1/logout?scope=local",token=a)
deny(lambda: rpc("erp_convert_project_estimate",conv,a))
def no_rows_or_denied(table,query):
    try:
        assert not get(table,query,a),table
    except ApiError as exc:
        assert exc.status in (401,403),exc
for table,query in [
    ("erp_members","user_id=eq."+a_id),
    ("erp_company_access","company_id=eq.1"),
    ("erp_company","id=eq.1"),
    ("erp_customers","id=eq."+customer["id"]),
    ("erp_projects","id=eq."+pid),
    ("erp_quotes","id=eq."+qid),
    ("erp_invoices","company_id=eq.1"),
    ("erp_expenses","company_id=eq.1"),
    ("erp_invoice_balances","company_id=eq.1"),
    ("erp_receipt_balances","company_id=eq.1"),
    ("erp_document_designs","company_id=eq.1"),
]:
    no_rows_or_denied(table,query)
deny(lambda:add("erp_customers",{"company_id":1,"name":"Revoked session write"},a))
deny(lambda:header_request("authenticated/erp-company-assets/"+header_path,a),(400,401,403,404))
deny(lambda:header_request("erp-company-assets/1/letterhead/"+str(uuid.uuid4())+".png",a,"POST",banner),(400,401,403,404))
deny(lambda:header_request("erp-project-files/1/"+pid+"/"+str(uuid.uuid4())+"_m18.png",a,"POST",banner),(400,401,403,404))
assert get("erp_company","id=eq.2",b)
assert not get("erp_company","id=eq.1",b)
print("M18_REVOKED_SESSION_ERP_HTTP_PASS")

# M18.2: third company is provisioned ONLY by a privileged local fixture.
# No customer-facing company creation or permission changes are allowed.

third=request("/rest/v1/erp_company",data={"id":3,"legal_name":"CI third company","short_name":"CI Third"},admin=True)[0]
assert third["id"]==3 and third["quotation_subject"]==""
c_email=f"ci-m18-third-{uuid.uuid4().hex}@example.com"
c_password=secrets.token_urlsafe(24)
c_id=request("/auth/v1/admin/users",data={"email":c_email,"password":c_password,"email_confirm":True},admin=True)["id"]
request("/rest/v1/erp_members",data={"user_id":c_id,"company_id":3,"display_name":"CI third admin","role":"admin"},admin=True)
request("/rest/v1/erp_company_access",data={"user_id":c_id,"company_id":3},admin=True)
c=request("/auth/v1/token?grant_type=password",data={"email":c_email,"password":c_password})["access_token"]
assert [r["id"] for r in get("erp_company","select=id",c)]==[3]
assert not get("erp_company","id=eq.3",b)
deny(lambda:add("erp_company",{"id":4,"legal_name":"Unauthorized","short_name":"Unauthorized"},c))
deny(lambda:add("erp_company_access",{"company_id":1,"user_id":c_id},c))
tc=add("erp_customers",{"company_id":3,"name":"CI third customer"},c)
tp=add("erp_projects",{"company_id":3,"customer_id":tc["id"],"name":"CI third project"},c)
deny(lambda:add("erp_projects",{"company_id":3,"customer_id":customer["id"],"name":"Cross company link"},c),(400,403,409))
deny(lambda:add("erp_customers",{"company_id":1,"name":"Cross company write"},c))
assert not get("erp_customers","id=eq."+customer["id"],c)
logo="3/logo/"+str(uuid.uuid4())+".png"
header_request("erp-company-assets/"+logo,c,"POST",banner)
assert rpc("erp_current_document_assets",{"p_company":3},c)["logo"]==logo
deny(lambda:header_request("authenticated/erp-company-assets/"+logo,b),(400,401,403,404))
deny(lambda:header_request("erp-company-assets/1/logo/"+str(uuid.uuid4())+".png",c,"POST",banner),(400,401,403,404))
file_path="3/"+tp["id"]+"/"+str(uuid.uuid4())+"_third.png"
header_request("erp-project-files/"+file_path,c,"POST",banner)
assert header_request("authenticated/erp-project-files/"+file_path,c)==banner
deny(lambda:header_request("authenticated/erp-project-files/"+file_path,b),(400,401,403,404))
deny(lambda:header_request("erp-project-files/3/"+pid+"/"+str(uuid.uuid4())+"_cross.png",c,"POST",banner),(400,401,403,404))
tq=add("erp_quotes",{"company_id":3,"project_id":tp["id"],"kind":"quotation","subject":"CI third quote","lines":[{"description":"Test","quantity":"1","unit":"SQM","rate":"100"}]},c)
tq=request("/rest/v1/erp_quotes?id=eq."+tq["id"],method="PATCH",data={"status":"issued"},token=c)[0]
assert tq["company_snapshot"]["document_assets"]["logo"]==logo
assert tq["net_fils"]==10000
assert not get("erp_quotes","id=eq."+tq["id"],b)
assert rpc("erp_financial_report",{"p_company":1,"p_start":"2026-12-15","p_end":"2026-12-15"},c) is None
print("M18_THIRD_TENANT_ISOLATION_PASS")

# Audit metadata is generated in the same transaction, not by clients.
events=get("erp_audit_events","company_id=eq.3&entity=eq.erp_quotes&record_key=eq."+tq["id"]+"&order=occurred_at.asc",c)
assert [e["operation"] for e in events]==["INSERT","UPDATE"]
assert all(e["actor_id"]==c_id and e["actor_kind"]=="authenticated" for e in events)
assert not get("erp_audit_events","company_id=eq.3",b)
assert not get("erp_audit_events","company_id=eq.1",c)
deny(lambda:add("erp_audit_events",{"company_id":3,"entity":"erp_quotes","record_key":tq["id"],"operation":"DELETE","actor_kind":"system"},c))
deny(lambda:request("/rest/v1/erp_audit_events?id=eq."+events[0]["id"],method="PATCH",data={"operation":"DELETE"},token=c))
deny(lambda:request("/rest/v1/erp_audit_events?id=eq."+events[0]["id"],method="DELETE",token=c))
# Rejected transactions do not create successful audit records.
assert len(get("erp_audit_events","company_id=eq.3&entity=eq.erp_projects",c))==1
# Local-only rehearsal: recover fixture attachment bytes into a new private
# object, compare exact contents, and verify the recovered copy remains scoped.
# This does not claim that hosted backups contain Storage object bytes.
recovered_bytes=header_request("authenticated/erp-project-files/"+file_path,c)
recovered_path="3/"+tp["id"]+"/"+str(uuid.uuid4())+"_recovered.png"
header_request("erp-project-files/"+recovered_path,c,"POST",recovered_bytes)
assert header_request("authenticated/erp-project-files/"+recovered_path,c)==banner
deny(lambda:header_request("authenticated/erp-project-files/"+recovered_path,b),(400,401,403,404))
print("M18_PRIVATE_FILE_RECOVERY_FIXTURE_PASS")

# Apply only the disposable M18 recovery candidate. The API origin guard
# above has already rejected every hosted URL; target the named local CI DB.
import subprocess
from pathlib import Path
subprocess.run(
    ["docker", "exec", "-i", "supabase_db_almaskan_erp_local",
     "psql", "-U", "postgres", "-d", "postgres", "-v", "ON_ERROR_STOP=1"],
    input=Path(__file__).with_name("m18_mfa_recovery_candidate.sql").read_bytes(),
    check=True,
)

# Genuine local Auth TOTP challenge, using only the synthetic third account.
# The authenticator secret and codes are never printed or persisted.
import base64
import hashlib
import hmac
import struct
def totp(secret):
    key=base64.b32decode(secret.upper()+"="*((-len(secret))%8))
    digest=hmac.new(key,struct.pack(">Q",int(time.time())//30),hashlib.sha1).digest()
    offset=digest[-1]&15
    return f"{(int.from_bytes(digest[offset:offset+4],'big')&0x7fffffff)%1000000:06d}"
# Retain a distinct password-only session from before MFA enrollment.
pre_enrollment=request("/auth/v1/token?grant_type=password",data={"email":c_email,"password":c_password})["access_token"]
assert get("erp_company","id=eq.3",pre_enrollment)
factor=request("/auth/v1/factors",data={"factor_type":"totp","friendly_name":"CI authenticator","issuer":"ERP CI"},token=c)
factor_id=factor["id"]
secret=factor["totp"]["secret"]
def verify_totp(token):
    # Avoid the end of a 30-second window for deterministic local CI.
    if int(time.time())%30>=27:time.sleep(4)
    challenge=request("/auth/v1/factors/"+factor_id+"/challenge",data={},token=token)
    return request("/auth/v1/factors/"+factor_id+"/verify",data={"challenge_id":challenge["id"],"code":totp(secret)},token=token)["access_token"]
enrolled_token=verify_totp(c)
assert get("erp_company","id=eq.3",enrolled_token)
password_only=request("/auth/v1/token?grant_type=password",data={"email":c_email,"password":c_password})["access_token"]
assert not get("erp_company","id=eq.3",password_only)
assert not get("erp_quotes","id=eq."+tq["id"],password_only)
assert not get("erp_audit_events","company_id=eq.3",password_only)
deny(lambda:header_request("authenticated/erp-project-files/"+file_path,password_only),(400,401,403,404))
deny(lambda:add("erp_customers",{"company_id":3,"name":"Unverified MFA attempt"},password_only))
# Auth implementations can reject reusing a TOTP in the same time window.
time.sleep(31-(int(time.time())%30))
c=verify_totp(password_only)
assert get("erp_company","id=eq.3",c)
assert get("erp_quotes","id=eq."+tq["id"],c)
assert header_request("authenticated/erp-project-files/"+file_path,c)==banner
assert not get("erp_company","id=eq.1",c)
print("M18_MFA_PASSWORD_ONLY_DENIAL_PASS")

request("/auth/v1/logout?scope=local",token=c)
assert not get("erp_audit_events","company_id=eq.3",c)
print("M18_APPEND_ONLY_AUDIT_HTTP_PASS")

# Lost-authenticator recovery uses an authorized owner, never a customer
# self-service bypass. This is a synthetic local user only.
recovery_path="/auth/v1/admin/users/"+c_id+"/factors/"+factor_id
denied_status=(401,403,404)
deny(lambda:request(recovery_path,method="DELETE",token=b),denied_status)
assert get("erp_company","id=eq.3",enrolled_token)
request(recovery_path,method="DELETE",admin=True)
# Neither an old AAL2 session nor an earlier password-only session
# can regain ERP access after the verified factor is removed.
for stale in (enrolled_token, pre_enrollment, password_only):
    assert not get("erp_company","id=eq.3",stale)
    assert not get("erp_audit_events","company_id=eq.3",stale)
    deny(lambda:header_request("authenticated/erp-project-files/"+file_path,stale),(400,401,403,404))
    deny(lambda:add("erp_customers",{"company_id":3,"name":"Stale recovery token"},stale))
# Recovery must not revoke unrelated users.
assert get("erp_company","id=eq.2",b)
assert not get("erp_company","id=eq.3",b)
deny(lambda:header_request("authenticated/erp-project-files/"+file_path,enrolled_token),(400,401,403,404))
recovered=request("/auth/v1/token?grant_type=password",data={"email":c_email,"password":c_password})["access_token"]
assert get("erp_company","id=eq.3",recovered)
assert not get("erp_company","id=eq.1",recovered)
request("/auth/v1/logout?scope=global",token=recovered)
assert not get("erp_company","id=eq.3",recovered)
print("M18_OWNER_MFA_RECOVERY_FIXTURE_PASS")



print("M19_ESTIMATION_AND_QUOTE_CONVERSION_HTTP_PASS")
