"""Local-only account provisioning and REST/storage smoke test.
Reads 'supabase status -o json' from stdin. Never use a hosted URL.
No credentials are written to repository files or printed.
"""
import argparse
import base64
import concurrent.futures
import datetime
import getpass
import json
import secrets
import sys
import urllib.error
import urllib.request
import uuid
from urllib.parse import urlencode, urlparse

parser = argparse.ArgumentParser()
parser.add_argument("--provision", action="store_true")
args = parser.parse_args()
cfg = json.load(sys.stdin)
url = cfg["API_URL"].rstrip("/")
parsed = urlparse(url)
if parsed.scheme != "http" or parsed.hostname not in ("127.0.0.1", "localhost") or parsed.port != 54321:
    raise SystemExit("REFUSED: requires the local ERP API on port 54321")
anon = cfg.get("ANON_KEY") or cfg.get("PUBLISHABLE_KEY")
service = cfg.get("SERVICE_ROLE_KEY") or cfg.get("SECRET_KEY")
if not anon or not service:
    raise SystemExit("Local public/admin keys unavailable")

class ApiError(Exception):
    def __init__(self, status):
        self.status = status
        super().__init__(f"HTTP {status}")

def request(path, method="GET", data=None, token=None, admin=False, binary=False, content_type="application/json"):
    key = service if admin else anon
    headers = {"apikey": key, "Authorization": "Bearer " + (token or key), "Prefer": "return=representation"}
    body = None
    if data is not None:
        headers["Content-Type"] = content_type
        body = data if isinstance(data, bytes) else json.dumps(data).encode()
    req = urllib.request.Request(url + path, data=body, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=25) as response:
            raw = response.read()
            return raw if binary else json.loads(raw) if raw else None
    except urllib.error.HTTPError as exc:
        raise ApiError(exc.code) from None

def rest(table, method="GET", data=None, token=None, admin=False, query=""):
    return request("/rest/v1/" + table + ("?" + query if query else ""), method, data, token, admin)

def insert(table, data, token):
    return rest(table, "POST", data, token)[0]

def patch(table, ident, data, token):
    rows = rest(table, "PATCH", data, token, query="id=eq." + ident)
    assert len(rows) == 1, "Unexpected update row count"
    return rows[0]

def deny(call):
    try:
        call()
    except ApiError as exc:
        assert exc.status in (400, 401, 403, 404, 409, 422), exc
        return
    raise AssertionError("Unauthorized/invalid request was accepted")

def provision(email, password, companies):
    user = request("/auth/v1/admin/users", "POST", {"email": email, "password": password, "email_confirm": True}, admin=True)
    uid = user["id"]
    rest("erp_members", "POST", {"user_id": uid, "company_id": 1, "display_name": "Synthetic tester", "role": "admin"}, admin=True)
    rest("erp_company_access", "POST", [{"user_id": uid, "company_id": c} for c in companies], admin=True)
    return request("/auth/v1/token?grant_type=password", "POST", {"email": email, "password": password})["access_token"]

suffix = uuid.uuid4().hex[:12]
if args.provision:
    email = f"tester-{suffix}@example.com"
    password = secrets.token_urlsafe(24)
    provision(email, password, [1, 2])
    # Intended only for the developer's local terminal, never CI.
    print("LOCAL TEST LOGIN:", email)
    print("LOCAL TEST PASSWORD:", password)
    raise SystemExit(0)

a = provision(f"ci-a-{suffix}@example.com", secrets.token_urlsafe(24), [1])
b = provision(f"ci-b-{suffix}@example.com", secrets.token_urlsafe(24), [2])
assert len(rest("erp_company", token=a)) == 1
assert rest("erp_company", token=a)[0]["id"] == 1
assert rest("erp_company", token=b)[0]["id"] == 2
deny(lambda: rest("erp_customers", token=None))
customer = insert("erp_customers", {"company_id": 1, "name": "CI synthetic customer"}, a)
project = insert("erp_projects", {"company_id": 1, "customer_id": customer["id"], "name": "CI synthetic project"}, a)
assert not rest("erp_projects", token=b, query="id=eq." + project["id"])
deny(lambda: insert("erp_projects", {"company_id": 2, "customer_id": customer["id"], "name": "Wrong company"}, b))
q = insert("erp_quotes", {"company_id": 1, "project_id": project["id"], "kind": "quotation", "subject": "CI quotation", "lines": [{"description": "Ceiling", "quantity": "100", "unit": "SQM", "rate": "100"}]}, a)
patch("erp_quotes", q["id"], {"status": "issued"}, a)
patch("erp_quotes", q["id"], {"status": "approved"}, a)
def draft():
    return insert("erp_invoices", {"company_id": 1, "project_id": project["id"], "quote_id": q["id"], "kind": "invoice", "billing_mode": "full", "subject": "CI competing claim"}, a)
i, j = draft(), draft()
def issue(row):
    try:
        patch("erp_invoices", row["id"], {"status": "issued"}, a)
        return True
    except ApiError as exc:
        assert exc.status in (400, 409, 422), exc
        return False
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
    issued = list(pool.map(issue, [i, j]))
assert sum(issued) == 1, "Concurrent issue must allow exactly one claim"
invoice = i if issued[0] else j
day = (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=4)).date().isoformat()
receipt = insert("erp_receipts", {"company_id": 1, "customer_id": customer["id"], "received_date": day, "amount_fils": 500000, "method": "cash"}, a)
def allocate():
    try:
        insert("erp_receipt_batches", {"company_id": 1, "receipt_id": receipt["id"], "inputs": [{"invoice_id": invoice["id"], "amount_fils": 500000}]}, a)
        return True
    except ApiError as exc:
        assert exc.status in (400, 409, 422), exc
        return False
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
    allocated = list(pool.map(lambda _: allocate(), range(2)))
assert sum(allocated) == 1, "Concurrent allocation must not exceed receipt credit"
balance = rest("erp_invoice_balances", token=a, query="id=eq." + invoice["id"])[0]
assert balance["outstanding_fils"] == 550000
# Real HTTP upload and download: a small synthetic PNG, no real company asset.
png = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aL6sAAAAASUVORK5CYII=")
asset = "/storage/v1/object/erp-company-assets/1/logo/" + str(uuid.uuid4()) + ".png"
request(asset, "POST", png, a, content_type="image/png")
assert request(asset, token=a, binary=True) == png
deny(lambda: request(asset, token=b, binary=True))
deny(lambda: request(asset, token=None, binary=True))
file_path = "/storage/v1/object/erp-project-files/1/" + project["id"] + "/" + str(uuid.uuid4()) + "_test.png"
request(file_path, "POST", png, a, content_type="image/png")
assert request(file_path, token=a, binary=True) == png
deny(lambda: request(file_path, token=b, binary=True))
assert not rest("erp_invoice_balances", token=b, query="id=eq." + invoice["id"])
report = request("/rest/v1/rpc/erp_financial_report", "POST", {"p_company": 1, "p_start": day, "p_end": day}, a)
assert report["current"]["outstanding_fils"] >= 550000
print("LOCAL_ERP_HTTP_SMOKE_PASS: authorization, concurrent issuance/allocation, private storage, report")
