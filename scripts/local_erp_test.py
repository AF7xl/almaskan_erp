"""Local-only account provisioning and REST/storage smoke test.
Reads 'supabase status -o json' from stdin. Never use a hosted URL.
No credentials are written to repository files or printed.
"""
import argparse
import base64
import concurrent.futures
import datetime
import json
import secrets
import sys
import urllib.error
import urllib.request
import uuid
from urllib.parse import urlparse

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
# Separate e-invoicing profile metadata, isolated from commercial records.
cp = insert("erp_einvoice_company_profiles", {"company_id": 1, "tin": "1990000001", "street": "Synthetic Street", "city": "Sharjah", "emirate": "SHJ"}, a)
bp = insert("erp_einvoice_customer_profiles", {"company_id": 1, "customer_id": customer["id"], "tin": "1990000002", "street": "Synthetic Buyer Street", "city": "Sharjah", "emirate": "SHJ"}, a)
assert cp["revision"] == 1 and bp["revision"] == 1
assert not rest("erp_einvoice_company_profiles", token=b)
assert not rest("erp_einvoice_customer_profiles", token=b)
deny(lambda: insert("erp_einvoice_customer_profiles", {"company_id": 2, "customer_id": customer["id"]}, b))
deny(lambda: rest("erp_einvoice_company_profiles", "PATCH", {"company_id": 2}, a, query="company_id=eq.1"))
deny(lambda: rest("erp_einvoice_company_profiles", "PATCH", {"tin": "123456789012345"}, a, query="company_id=eq.1"))
deny(lambda: rest("erp_einvoice_customer_profiles", "PATCH", {"emirate": "INVALID"}, a, query="company_id=eq.1"))
assert rest("erp_einvoice_customer_profiles", "PATCH", {"city": "Dubai"}, b, query="company_id=eq.1") == []
updated_profile = rest("erp_einvoice_company_profiles", "PATCH", {"city": "Dubai", "revision": 2}, a, query="company_id=eq.1&revision=eq.1")
assert len(updated_profile) == 1 and updated_profile[0]["revision"] == 2
assert rest("erp_einvoice_company_profiles", "PATCH", {"city": "Ajman"}, a, query="company_id=eq.1&revision=eq.1") == []
print("EINVOICE_PROFILE_SECURITY_PASS")
project = insert("erp_projects", {"company_id": 1, "customer_id": customer["id"], "name": "CI synthetic project"}, a)
assert not rest("erp_projects", token=b, query="id=eq." + project["id"])
deny(lambda: insert("erp_projects", {"company_id": 2, "customer_id": customer["id"], "name": "Wrong company"}, b))
q = insert("erp_quotes", {"company_id": 1, "project_id": project["id"], "kind": "quotation", "subject": "CI quotation", "lines": [{"description": "Ceiling", "quantity": "100", "unit": "SQM", "rate": "100"}]}, a)
patch("erp_quotes", q["id"], {"status": "issued"}, a)
patch("erp_quotes", q["id"], {"status": "approved"}, a)
# Explicit revocation preserves issued content and prevents older approvals resurfacing.
def unapprove_payload(row):
    return {"company_id": 1, "quote_id": row["id"], "expected_version": row["version"]}
uq = insert("erp_quotes", {"company_id": 1, "project_id": project["id"], "kind": "quotation", "subject": "CI unapproval", "lines": [{"description": "Ceiling", "quantity": "1", "unit": "SQM", "rate": "100"}]}, a)
uq = patch("erp_quotes", uq["id"], {"status": "issued"}, a)
uq = patch("erp_quotes", uq["id"], {"status": "approved"}, a)
deny(lambda: patch("erp_quotes", uq["id"], {"status": "issued"}, a))
deny(lambda: insert("erp_quote_unapprovals", unapprove_payload(uq), b))
ur = insert("erp_quotes", {"company_id": 1, "project_id": project["id"], "kind": "quotation", "previous_id": uq["id"], "subject": "CI unapproval revision", "lines": [{"description": "Ceiling", "quantity": "2", "unit": "SQM", "rate": "100"}]}, a)
ur = patch("erp_quotes", ur["id"], {"status": "issued"}, a)
ur = patch("erp_quotes", ur["id"], {"status": "approved"}, a)
deny(lambda: insert("erp_quote_unapprovals", unapprove_payload(uq), a))
deny(lambda: insert("erp_quote_unapprovals", {**unapprove_payload(ur), "expected_version": ur["version"]-1}, a))
event = insert("erp_quote_unapprovals", unapprove_payload(ur), a)
assert len(event["approved_versions"]) == 2
assert not rest("erp_quote_unapprovals", token=b, query="id=eq." + event["id"])
for old in (uq, ur):
    changed = rest("erp_quotes", token=a, query="id=eq." + old["id"])[0]
    assert changed["status"] == "issued"
    for field in ("quote_number", "issued_at", "lines", "net_fils", "total_fils", "section_headers"):
        assert changed[field] == old[field], field
deny(lambda: insert("erp_quote_unapprovals", unapprove_payload(ur), a))
ur = patch("erp_quotes", ur["id"], {"status": "approved"}, a)
print("QUOTE_UNAPPROVAL_PASS")
# Custom units are valid in all three entry paths; invalid units remain rejected.
custom_line = {"description": "Custom unit", "quantity": "2.5", "unit": "KG", "rate": "10"}
custom_quote = insert("erp_quotes", {"company_id": 1, "project_id": project["id"], "kind": "quotation", "subject": "Custom unit", "lines": [custom_line]}, a)
assert custom_quote["lines"][0]["unit"] == "KG" and custom_quote["net_fils"] == 2500
deny(lambda: insert("erp_quotes", {"company_id": 1, "project_id": project["id"], "kind": "quotation", "subject": "Invalid unit", "lines": [{**custom_line, "unit": "???"}]}, a))
custom_invoice = insert("erp_invoices", {"company_id": 1, "project_id": project["id"], "kind": "invoice", "billing_mode": "manual", "subject": "Custom unit", "inputs": [custom_line]}, a)
assert custom_invoice["lines"][0]["unit"] == "KG" and custom_invoice["net_fils"] == 2500
custom_service = insert("erp_services", {"company_id": 1, "name": "CI custom unit", "description": "Custom unit", "unit": "KG", "rate_fils": 1000}, a)
assert custom_service["unit"] == "KG"
print("CUSTOM_UNITS_PASS")
def draft():
    return insert("erp_invoices", {"company_id": 1, "project_id": project["id"], "quote_id": q["id"], "kind": "invoice", "billing_mode": "full", "subject": "CI competing claim"}, a)
i, j = draft(), draft()
q_approved = rest("erp_quotes", token=a, query="id=eq." + q["id"])[0]
deny(lambda: insert("erp_quote_unapprovals", unapprove_payload(q_approved), a))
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

# Verify issued document snapshots, both invoice kinds, financial corrections,
# project purchase splits and all private storage bucket types.
def one(table, ident, token=a):
    rows = rest(table, token=token, query="id=eq." + ident)
    assert len(rows) == 1
    return rows[0]

def report_for():
    return request("/rest/v1/rpc/erp_financial_report", "POST",
                   {"p_company": 1, "p_start": day, "p_end": day}, a)

# Release an allocation, full credit the original, then issue a replacement.
insert("erp_receipt_corrections", {"company_id": 1, "receipt_id": receipt["id"], "kind": "unallocate",
       "reason": "Synthetic allocation correction", "inputs": [{"invoice_id": invoice["id"], "amount_fils": 500000}]}, a)
assert one("erp_receipt_balances", receipt["id"])["credit_fils"] == 500000
credit = insert("erp_invoice_credits", {"company_id": 1, "invoice_id": invoice["id"], "reason": "Synthetic full cancellation"}, a)
assert one("erp_invoice_balances", invoice["id"])["outstanding_fils"] == 0
deny(lambda: insert("erp_invoice_credits", {"company_id": 1, "invoice_id": invoice["id"], "reason": "Duplicate full credit"}, a))
patch("erp_company", "1", {"trn": "123456789012345", "address": "Synthetic local test address"}, a)
replacement = insert("erp_invoices", {"company_id": 1, "project_id": project["id"], "quote_id": q["id"],
                      "kind": "tax_invoice", "billing_mode": "full", "subject": "Replacement claim", "supply_date": day}, a)
replacement = patch("erp_invoices", replacement["id"], {"status": "issued"}, a)
assert replacement["net_fils"] == 1000000 and replacement["vat_fils"] == 50000
assert replacement["company_snapshot"]["document_assets"]["logo"] == asset.split("/erp-company-assets/")[1]
# Replacing the current asset must not change the issued snapshot.
new_asset = "/storage/v1/object/erp-company-assets/1/logo/" + str(uuid.uuid4()) + ".png"
request(new_asset, "POST", png, a, content_type="image/png")
assert one("erp_invoices", replacement["id"])["company_snapshot"]["document_assets"]["logo"] == asset.split("/erp-company-assets/")[1]
insert("erp_receipt_batches", {"company_id": 1, "receipt_id": receipt["id"], "inputs":
       [{"invoice_id": replacement["id"], "amount_fils": 500000}]}, a)
reversal = insert("erp_receipt_corrections", {"company_id": 1, "receipt_id": receipt["id"], "kind": "void",
                  "reason": "Synthetic failed payment"}, a)
assert one("erp_receipt_balances", receipt["id"])["effective_amount_fils"] == 0
assert one("erp_invoice_balances", replacement["id"])["outstanding_fils"] == 1050000
deny(lambda: insert("erp_receipt_batches", {"company_id": 1, "receipt_id": receipt["id"], "inputs":
     [{"invoice_id": replacement["id"], "amount_fils": 1}]}, a))

project2 = insert("erp_projects", {"company_id": 1, "customer_id": customer["id"], "name": "CI second project"}, a)
expense = insert("erp_expenses", {"company_id": 1, "kind": "material", "expense_date": day, "supplier": "Synthetic supplier",
                 "invoice_reference": "CI-" + suffix, "net_fils": 500000, "vat_fils": 25000, "allocation_inputs":
                 [{"project_id": project["id"], "net_fils": 250000}, {"project_id": project2["id"], "net_fils": 150000}]}, a)
assert expense["unallocated_net_fils"] == 100000
assert expense["gross_fils"] == 525000
assert sum(x["gross_fils"] for x in expense["allocations"]) == 420000
deny(lambda: insert("erp_expenses", {"company_id": 1, "kind": "material", "expense_date": day, "supplier": "Synthetic supplier",
     "invoice_reference": "CI-" + suffix, "net_fils": 500000}, a))
evidence = "/storage/v1/object/erp-expense-files/1/" + expense["id"] + "/" + str(uuid.uuid4()) + "_test.png"
request(evidence, "POST", png, a, content_type="image/png")
assert request(evidence, token=a, binary=True) == png
deny(lambda: request(evidence, token=b, binary=True))
# A tiny valid synthetic PDF for storage transport and immutability testing.
def tiny_pdf():
    result = bytearray(b"%PDF-1.4\n")
    offsets = [0]
    for n, obj in enumerate([b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                             b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >>"], 1):
        offsets.append(len(result))
        result.extend(str(n).encode() + b" 0 obj\n" + obj + b"\nendobj\n")
    xref = len(result)
    result.extend(b"xref\n0 4\n0000000000 65535 f \n")
    for offset in offsets[1:]:
        result.extend(f"{offset:010d} 00000 n \n".encode())
    result.extend(f"trailer\n<< /Size 4 /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode())
    return bytes(result)

pdf = tiny_pdf()
for kind, row in [("quote", q), ("invoice", replacement), ("receipt", receipt), ("credit", credit), ("receipt-correction", reversal)]:
    path = "/storage/v1/object/erp-issued-pdfs/1/" + kind + "/" + row["id"] + ".pdf"
    request(path, "POST", pdf, a, content_type="application/pdf")
    assert request(path, token=a, binary=True) == pdf
    deny(lambda: request(path, token=b, binary=True))
    deny(lambda: request(path, "PUT", pdf + b"changed", a, content_type="application/pdf"))
    assert request(path, token=a, binary=True) == pdf
draft_path = "/storage/v1/object/erp-issued-pdfs/1/invoice/" + (j if issued[0] else i)["id"] + ".pdf"
deny(lambda: request(draft_path, "POST", pdf, a, content_type="application/pdf"))
# Reconcile the specific customer and project, independent of earlier local test runs.
statement = request("/rest/v1/rpc/erp_statement", "POST", {"p_company": 1, "p_customer": customer["id"],
                    "p_project": None, "p_start": day, "p_end": day}, a)
assert statement["closing_fils"] == 1050000
rp = next(p for p in report_for()["projects"] if p["id"] == project["id"])
assert rp["billed_net_fils"] == 1000000 and rp["outstanding_fils"] == 1050000
assert rp["material_cost_fils"] == 262500
print("LOCAL_ERP_FINAL_PASS: tax invoice, asset snapshot, corrections, expense allocations, all four private buckets, archive immutability and reconciliation")

# Removed zero-value master records disappear from current reports and counts.
empty_customer = insert("erp_customers", {"company_id": 1, "name": "CI removed customer"}, a)
empty_project = insert("erp_projects", {"company_id": 1, "customer_id": empty_customer["id"], "name": "CI removed project"}, a)
before = report_for()
insert("erp_record_removals", {"company_id": 1, "entity": "erp_customers", "record_id": empty_customer["id"]}, a)
after = report_for()
assert after["current"]["project_count"] == before["current"]["project_count"] - 1
assert not any(x["id"] == empty_project["id"] for x in after["projects"])
assert not any(x["id"] == empty_customer["id"] for x in after["customers"])
assert before["period"] == after["period"]
# Removal must not erase actual accounts or change financial balances.
before = report_for()
insert("erp_record_removals", {"company_id": 1, "entity": "erp_projects", "record_id": project["id"]}, a)
after = report_for()
assert after["current"]["project_count"] == before["current"]["project_count"] - 1
retained_project = next(x for x in after["projects"] if x["id"] == project["id"])
assert retained_project["removed"] and retained_project["outstanding_fils"] == 1050000
assert after["current"]["outstanding_fils"] == before["current"]["outstanding_fils"]
assert after["period"] == before["period"]
print("REMOVED_RECORD_REPORT_PASS")

# Extended release security checks: exercise every business register using a
# real JWT for the other company, and then a deactivated account's existing JWT.
def inaccessible(table, token):
    try:
        rows = rest(table, token=token, query="company_id=eq.1&limit=1")
        assert rows == [], f"Cross-company read accepted for {table}"
    except ApiError as exc:
        assert exc.status in (401, 403, 404), (table, exc.status)

protected_tables = [
    "erp_customers", "erp_customer_contacts", "erp_projects", "erp_quotes",
    "erp_invoices", "erp_invoice_balances", "erp_receipts", "erp_receipt_balances",
    "erp_receipt_batches", "erp_receipt_corrections", "erp_invoice_credits",
    "erp_allocations", "erp_expenses", "erp_project_material_costs",
    "erp_expense_history", "erp_services", "erp_record_removals",
    "erp_quote_cancellations", "erp_quote_unapprovals",
    "erp_einvoice_company_profiles", "erp_einvoice_customer_profiles",
    "erp_wafeq_contract_samples",
]
for table in protected_tables:
    inaccessible(table, b)
    inaccessible(table, None)

foreign_report = request("/rest/v1/rpc/erp_financial_report", "POST",
    {"p_company": 1, "p_start": day, "p_end": day}, b)
assert foreign_report is None
deny(lambda: patch("erp_invoices", replacement["id"], {"total_fils": 1}, a))
deny(lambda: insert("erp_expenses", {"company_id": 1, "kind": "admin",
    "expense_date": day, "description": "Invalid negative expense", "net_fils": -1}, a))
before_cancel = report_for()
cancelled = patch("erp_expenses", expense["id"], {"is_void": True, "correction_reason": "CI cancellation"}, a)
assert cancelled["is_void"] and cancelled["gross_fils"] == 0
assert cancelled["allocation_inputs"] == [] and cancelled["allocations"] == []
assert not rest("erp_project_material_costs", token=a, query="expense_id=eq." + expense["id"])
assert report_for()["period"]["material_purchase_cost_fils"] == before_cancel["period"]["material_purchase_cost_fils"] - 525000
deny(lambda: patch("erp_expenses", expense["id"], {"is_void": False, "correction_reason": "Invalid reopening"}, a))
# The already issued JWT must not bypass live membership revocation.
inactive = provision(f"ci-inactive-{suffix}@example.com", secrets.token_urlsafe(24), [1])
uid = json.loads(base64.urlsafe_b64decode(inactive.split(".")[1] + "=" * (-len(inactive.split(".")[1]) % 4)))["sub"]
assert rest("erp_company", token=inactive)[0]["id"] == 1
rest("erp_members", "PATCH", {"active": False}, admin=True, query="user_id=eq." + uid)
assert not rest("erp_company", token=inactive)
for table in protected_tables:
    inaccessible(table, inactive)
deny(lambda: request(asset, token=inactive, binary=True))
print("RELEASE_SECURITY_AND_EXPENSE_CANCELLATION_PASS")

# Delete a synthetic project attachment via the Storage API. Unauthorized
# attempts may return an empty success response, so verify bytes remain.
def try_delete(path, token):
    try:
        request(path, "DELETE", token=token)
    except ApiError as exc:
        assert exc.status in (400, 401, 403, 404, 409, 422), exc

for token in (None, b, inactive):
    try_delete(file_path, token)
    assert request(file_path, token=a, binary=True) == png
# Expense evidence, company asset snapshots and issued PDF archives stay protected.
for protected_path, expected in [(evidence, png), (asset, png), (path, pdf)]:
    try_delete(protected_path, a)
    assert request(protected_path, token=a, binary=True) == expected
request(file_path, "DELETE", token=a)
deny(lambda: request(file_path, token=a, binary=True))
print("PROJECT_FILE_DELETION_PASS")


# The XML RPC is service-only, namespace-aware, and rejects DTDs.
xml_rpc = "/rest/v1/rpc/erp_verify_wafeq_contract_xml"
xml_unsafe = {"p_xml": '<!DOCTYPE a [<!ENTITY x SYSTEM "file:///etc/passwd">]><a>&x;</a>', "p_expected": {}}
deny(lambda: request(xml_rpc, "POST", xml_unsafe, token=a))
deny(lambda: request(xml_rpc, "POST", xml_unsafe))
assert request(xml_rpc, "POST", xml_unsafe, admin=True)["status"] == "unavailable"
print("WAFEQ_XML_VERIFIER_ACL_PASS")

# The backend preparation service may read removal evidence but not change it.
removal_evidence = rest("erp_record_removals", admin=True, query="select=record_id,entity&company_id=eq.1&order=record_id.asc")
assert len(removal_evidence) >= 2
deny(lambda: rest("erp_record_removals", "PATCH", {"entity": "erp_invoices"}, admin=True, query="company_id=eq.1"))
deny(lambda: rest("erp_record_removals", "DELETE", admin=True, query="company_id=eq.1"))
assert rest("erp_record_removals", admin=True, query="select=record_id,entity&company_id=eq.1&order=record_id.asc") == removal_evidence
print("EINVOICE_REMOVAL_EVIDENCE_READ_PASS")

# Unified business profiles use one invoker transaction and preserve snapshots.
profile_rpc="/rest/v1/rpc/erp_save_business_profile"
profile_id=str(uuid.uuid4())
base={"name":"Synthetic unified business","customer_type":"company","address":"Synthetic street","trn":"199000000200003","phone":"","email":""}
party={"tin":"1990000002","street":"Synthetic street","city":"Sharjah","emirate":"SHJ","licence_number":"TEST-1","licence_authority":"Synthetic authority","website":"https://example.com","billing_email":"billing@example.com","po_box":"123"}
payload={"p_company":1,"p_customer":profile_id,"p_create":True,"p_base":base,"p_party":party,"p_expected_base":None,"p_expected_revision":None}
deny(lambda:request(profile_rpc,"POST",payload))
deny(lambda:request(profile_rpc,"POST",payload,token=b))
deny(lambda:request(profile_rpc,"POST",{**payload,"p_party":{**party,"emirate":"INVALID"}},token=a))
assert not rest("erp_customers",token=a,query="id=eq."+profile_id)
first=request(profile_rpc,"POST",payload,token=a)
assert first["revision"]==1
assert request(profile_rpc,"POST",payload,token=a)==first
assert rest("erp_einvoice_customer_profiles",token=a,query="customer_id=eq."+profile_id)[0]["billing_email"]=="billing@example.com"
edited={**payload,"p_create":False,"p_expected_base":base,"p_expected_revision":1,"p_base":{**base,"name":"Synthetic updated business"},"p_party":{**party,"city":"Dubai","emirate":"DXB"}}
assert request(profile_rpc,"POST",edited,token=a)["revision"]==2
assert request(profile_rpc,"POST",edited,token=a)["revision"]==2
deny(lambda:request(profile_rpc,"POST",{**edited,"p_base":{**base,"name":"Stale change"}},token=a))
assert rest("erp_customers",token=a,query="id=eq."+profile_id)[0]["name"]=="Synthetic updated business"
assert not rest("erp_einvoice_customer_profiles",token=b,query="customer_id=eq."+profile_id)
company_keys=["short_name","legal_name","address","trn","phone","email","bank_name","bank_account_name","bank_account_number","iban","bank_branch","quotation_terms","quotation_subject","quotation_notes","invoice_subject","invoice_notes","additional_units"]
company_base=rest("erp_company",token=a,query="id=eq.1&select="+",".join(company_keys))[0]
company_party=rest("erp_einvoice_company_profiles",token=a,query="company_id=eq.1")[0]
company_payload={"p_company":1,"p_customer":None,"p_create":False,"p_base":company_base,"p_expected_base":company_base,"p_party":{k:company_party[k] for k in party},"p_expected_revision":company_party["revision"]}
company_payload["p_party"]["billing_email"]="company@example.com"
deny(lambda:request(profile_rpc,"POST",company_payload,token=b))
assert request(profile_rpc,"POST",company_payload,token=a)["revision"]==company_party["revision"]+1
assert rest("erp_einvoice_company_profiles",token=a,query="company_id=eq.1")[0]["billing_email"]=="company@example.com"
print("UNIFIED_BUSINESS_PROFILE_ATOMIC_SECURITY_PASS")

# Actual draft evidence and synthetic submission registers are inaccessible
# directly to ordinary clients. Service role may not alter/delete evidence.
for table in ["erp_einvoice_local_drafts","erp_wafeq_erp_test"]:
    deny(lambda:rest(table,token=a))
    deny(lambda:rest(table,token=b))
    assert isinstance(rest(table,admin=True),list)
deny(lambda:rest("erp_einvoice_local_drafts","PATCH",{"evidence":{}},admin=True,query="company_id=eq.1"))
deny(lambda:rest("erp_einvoice_local_drafts","DELETE",admin=True,query="company_id=eq.1"))
deny(lambda:rest("erp_wafeq_erp_test","PATCH",{"payload":"changed"},admin=True,query="company_id=eq.1"))
deny(lambda:rest("erp_wafeq_erp_test","DELETE",admin=True,query="company_id=eq.1"))
print("EINVOICE_DRAFT_AND_SYNTHETIC_REGISTER_ACL_PASS")

# Local review receipt: isolated synthetic archive, no external provider calls.
review_user = request("/auth/v1/user",token=a)["id"]
foreign_user = request("/auth/v1/user",token=b)["id"]
def review_archive(source, version=None):
    return rest("erp_einvoice_local_drafts","POST",{"company_id":1,"invoice_id":source["id"],"source_version":source["version"] if version is None else version,"content_sha256":uuid.uuid4().hex*2,"evidence":{"draft_status":"draft_prepared","send_enabled":False},"prepared_by":review_user},admin=True)[0]
review_source=one("erp_invoices",replacement["id"])
review_draft=review_archive(review_source)
review_rpc="/rest/v1/rpc/erp_record_einvoice_local_review"
review_args={"p_company":1,"p_draft":review_draft["id"],"p_user":review_user,"p_fingerprint":review_draft["content_sha256"]}
deny(lambda:request(review_rpc,"POST",review_args,token=a))
deny(lambda:request(review_rpc,"POST",review_args,token=b))
deny(lambda:request(review_rpc,"POST",{**review_args,"p_user":foreign_user},admin=True))
deny(lambda:request(review_rpc,"POST",{**review_args,"p_company":2},admin=True))
deny(lambda:request(review_rpc,"POST",{**review_args,"p_fingerprint":"0"*64},admin=True))
review_receipt=request(review_rpc,"POST",review_args,admin=True)
assert review_receipt["status"]=="local_review_recorded" and review_receipt["send_enabled"] is False
assert request(review_rpc,"POST",review_args,admin=True)==review_receipt
assert len(rest("erp_einvoice_local_reviews",admin=True,query="draft_id=eq."+review_draft["id"]))==1
deny(lambda:rest("erp_einvoice_local_reviews",token=a))
deny(lambda:rest("erp_einvoice_local_reviews","PATCH",{"send_enabled":True},admin=True,query="draft_id=eq."+review_draft["id"]))
deny(lambda:rest("erp_einvoice_local_reviews","DELETE",admin=True,query="draft_id=eq."+review_draft["id"]))
stale_draft=review_archive(review_source,review_source["version"]+1)
deny(lambda:request(review_rpc,"POST",{**review_args,"p_draft":stale_draft["id"],"p_fingerprint":stale_draft["content_sha256"]},admin=True))
print("EINVOICE_LOCAL_REVIEW_RECEIPT_PASS")

# Webhook inbox is service-only and append-only.
deny(lambda:rest('erp_wafeq_sandbox_events',token=a))
deny(lambda:rest('erp_wafeq_sandbox_events',token=b))
assert isinstance(rest('erp_wafeq_sandbox_events',admin=True),list)
deny(lambda:rest('erp_wafeq_sandbox_events','PATCH',{'status_hint':'failed'},admin=True,query='is_test=eq.true'))
deny(lambda:rest('erp_wafeq_sandbox_events','DELETE',admin=True,query='is_test=eq.true'))
print('EINVOICE_SANDBOX_WEBHOOK_INBOX_ACL_PASS')

# Live connection grants must never be available directly to clients.
deny(lambda:rest('erp_wafeq_live_connections',token=a))
deny(lambda:rest('erp_wafeq_live_connections',token=b))
assert isinstance(rest('erp_wafeq_live_connections',admin=True),list)
print('EINVOICE_LIVE_CONNECTION_ACL_PASS')

# Production journal is locked; even the service role cannot reserve or change it.
for token in [a,b]:
    deny(lambda:rest('erp_einvoice_live_submissions',token=token))
assert rest('erp_einvoice_live_submissions',admin=True,query='select=id,company_id,invoice_id,draft_id,status,document_id,submission_status,updated_at')==[]
deny(lambda:rest('erp_einvoice_live_submissions',admin=True,query='select=payload'))
deny(lambda:rest('erp_einvoice_live_submissions','POST',{},admin=True))
deny(lambda:rest('erp_einvoice_live_submissions','PATCH',{'status':'accepted'},admin=True,query='company_id=eq.1'))
deny(lambda:rest('erp_einvoice_live_submissions','DELETE',admin=True,query='company_id=eq.1'))
print('EINVOICE_LIVE_JOURNAL_RELEASE_LOCK_PASS')

# Release-candidate functions are private, including to the service role.
for table in ['erp_einvoice_live_validations','erp_einvoice_live_approvals']:
    for token in [a,b]:
        deny(lambda:rest(table,token=token))
    deny(lambda:rest(table,admin=True))
    deny(lambda:rest(table,'POST',{},admin=True))
for name,args in [
    ('erp_live_submission_release_enabled',{}),
    ('erp_live_reserve_validated_invoice',{'p_company':1,'p_validation':review_draft['id'],'p_user':review_user}),
    ('erp_live_claim_submission',{'p_company':1,'p_id':review_draft['id'],'p_user':review_user}),
    ('erp_live_finish_submission',{'p_company':1,'p_id':review_draft['id'],'p_expected':'submitting','p_next':'uncertain'})
]:
    for token in [a,b]:
        deny(lambda:request('/rest/v1/rpc/'+name,'POST',args,token=token))
    deny(lambda:request('/rest/v1/rpc/'+name,'POST',args,admin=True))
print('EINVOICE_LIVE_ATOMIC_SERVICE_RELEASE_LOCK_PASS')

# Tracking history and queue remain inaccessible even to the runtime role.
for table in ['erp_einvoice_live_tracking_jobs','erp_einvoice_live_observations']:
    for token in [a,b]:
        deny(lambda:rest(table,token=token))
    deny(lambda:rest(table,admin=True))
    deny(lambda:rest(table,'POST',{},admin=True))
for name,args in [('erp_live_claim_tracking',{'p_company':1}),('erp_live_finish_tracking',{'p_company':1,'p_submission':review_draft['id'],'p_lease':review_draft['id'],'p_http':503})]:
    for token in [a,b]:
        deny(lambda:request('/rest/v1/rpc/'+name,'POST',args,token=token))
    deny(lambda:request('/rest/v1/rpc/'+name,'POST',args,admin=True))
print('EINVOICE_LIVE_TRACKING_QUEUE_RELEASE_LOCK_PASS')

for name,args in [('erp_live_claim_next_tracking',{}),('erp_live_tracking_lease_active',{'p_company':1,'p_submission':review_draft['id'],'p_lease':review_draft['id']})]:
    for token in [a,b]:
        deny(lambda:request('/rest/v1/rpc/'+name,'POST',args,token=token))
    deny(lambda:request('/rest/v1/rpc/'+name,'POST',args,admin=True))
print('EINVOICE_LIVE_WORKER_RPC_LOCK_PASS')

status_rpc='/rest/v1/rpc/erp_list_live_submission_status'
status_args={'p_company':1,'p_user':review_user}
deny(lambda:request(status_rpc,'POST',status_args,token=a))
deny(lambda:request(status_rpc,'POST',status_args,token=b))
deny(lambda:request(status_rpc,'POST',{**status_args,'p_user':foreign_user},admin=True))
deny(lambda:request(status_rpc,'POST',status_args,admin=True))
register=request('/rest/v1/rpc/erp_session_live_register','POST',{'p_company':1,'p_register':'outgoing'},token=a)
assert register['environment']=='live' and register['send_enabled'] is False and register['rows']==[]
for name,args in [('erp_live_store_validation',{'p_company':1,'p_draft':review_draft['id'],'p_user':review_user,'p_payload':'{}','p_hash':'0'*64,'p_response':{},'p_attempt':review_draft['id'],'p_taxpayer':'txpay_ci','p_grant':'tgr_ci'}),('erp_live_confirm_and_reserve',{'p_company':1,'p_validation':review_draft['id'],'p_user':review_user,'p_hash':'0'*64})]:
    deny(lambda:request('/rest/v1/rpc/'+name,'POST',args,admin=True))
    deny(lambda:request('/rest/v1/rpc/'+name,'POST',args,token=a))
print('EINVOICE_LIVE_REGISTER_SCOPE_AND_CONFIRMATION_LOCK_PASS')

for token in [a,b]:
    deny(lambda:request('/rest/v1/rpc/erp_live_load_workflow_record','POST',{'p_company':1,'p_user':review_user,'p_kind':'draft','p_id':review_draft['id']},token=token))
deny(lambda:request('/rest/v1/rpc/erp_live_load_workflow_record','POST',{'p_company':1,'p_user':review_user,'p_kind':'draft','p_id':review_draft['id']},admin=True))
print('EINVOICE_LIVE_WORKFLOW_RECORD_LOCK_PASS')

# Independent release evidence is not writable/readable by clients or runtime.
for token in [a,b]:
    deny(lambda:rest('erp_live_independent_reviews',token=token))
deny(lambda:rest('erp_live_independent_reviews',admin=True))
deny(lambda:rest('erp_live_independent_reviews','POST',{},admin=True))
for token in [a,b]:
    deny(lambda:request('/rest/v1/rpc/erp_live_independent_gate','POST',{'p_company':1,'p_user':review_user,'p_draft':review_draft['id'],'p_evidence':'0'*64,'p_payload_hash':'0'*64,'p_attempt':review_draft['id']},token=token))
deny(lambda:request('/rest/v1/rpc/erp_live_independent_gate','POST',{'p_company':1,'p_user':review_user,'p_draft':review_draft['id'],'p_evidence':'0'*64,'p_payload_hash':'0'*64,'p_attempt':review_draft['id']},admin=True))
print('EINVOICE_INDEPENDENT_REVIEW_LOCK_PASS')

for token in [a,b]:
    deny(lambda:rest('erp_einvoice_live_recovery_jobs',token=token))
deny(lambda:rest('erp_einvoice_live_recovery_jobs',admin=True))
deny(lambda:request('/rest/v1/rpc/erp_live_claim_recovery','POST',{},admin=True))
print('EINVOICE_AUTOMATIC_RECOVERY_LOCK_PASS')

# Synthetic independent review fixture (local CI only).
independent_token=provision(f"ci-independent-{suffix}@example.com",secrets.token_urlsafe(24),[1])
gate_quote=insert("erp_quotes",{"company_id":1,"project_id":project["id"],"kind":"quotation","subject":"CI independent gate quotation","lines":[{"description":"Fictional service","quantity":"1","unit":"SQM","rate":"10000"}]},a)
gate_quote=patch("erp_quotes",gate_quote["id"],{"status":"issued"},a)
gate_quote=patch("erp_quotes",gate_quote["id"],{"status":"approved"},a)
gate_invoice=insert("erp_invoices",{"company_id":1,"project_id":project["id"],"quote_id":gate_quote["id"],"kind":"tax_invoice","billing_mode":"tax_percent","taxable_base_fils":gate_quote["net_fils"],"installment_percent":30,"inputs":[],"subject":"CI production gate first stage","supply_date":day},a)
gate_invoice=patch("erp_invoices",gate_invoice["id"],{"status":"issued"},a)
assert gate_invoice["prior_net_fils"]==0 and gate_invoice["net_fils"]==300000 and gate_invoice["vat_fils"]==15000
print("EINVOICE_INDEPENDENT_GATE_FIXTURE_CREATED")

# Credit note planning remains private and release locked.
for token in [a,b]:
    deny(lambda:rest('erp_einvoice_credit_drafts',token=token))
deny(lambda:rest('erp_einvoice_credit_drafts',admin=True))
deny(lambda:rest('erp_einvoice_credit_drafts','POST',{},admin=True))
credit_args={'p_company':1,'p_user':review_user,'p_original':review_draft['id'],'p_request':review_draft['id'],'p_net':100,'p_reason':'Synthetic request'}
for token in [a,b]:
    deny(lambda:request('/rest/v1/rpc/erp_prepare_live_credit_draft','POST',credit_args,token=token))
deny(lambda:request('/rest/v1/rpc/erp_prepare_live_credit_draft','POST',credit_args,admin=True))
print('EINVOICE_CREDIT_DRAFT_ACL_PASS')

credit_list='/rest/v1/rpc/erp_list_einvoice_credit_workspace'
deny(lambda:request(credit_list,'POST',{'p_company':1,'p_user':review_user},token=a))
deny(lambda:request(credit_list,'POST',{'p_company':1,'p_user':foreign_user},admin=True))
deny(lambda:request(credit_list,'POST',{'p_company':1,'p_user':review_user},admin=True))
credit_workspace=request('/rest/v1/rpc/erp_session_live_register','POST',{'p_company':1,'p_register':'credit'},token=a)
assert credit_workspace['originals']==[] and credit_workspace['plans']==[] and credit_workspace['send_enabled'] is False and credit_workspace['financial_posted'] is False
deny(lambda:rest('erp_einvoice_credit_abandonments','POST',{},admin=True))
deny(lambda:request('/rest/v1/rpc/erp_abandon_live_credit_draft','POST',{'p_company':1,'p_user':review_user,'p_draft':review_draft['id'],'p_reason':'Synthetic discard'},admin=True))
print('EINVOICE_CREDIT_WORKSPACE_SCOPE_PASS')

for table in ['erp_einvoice_credit_reviews','erp_einvoice_credit_issuances','erp_einvoice_credit_observations']:
    deny(lambda:rest(table,token=a))
    deny(lambda:rest(table,admin=True))
    deny(lambda:rest(table,'POST',{},admin=True))
deny(lambda:request('/rest/v1/rpc/erp_credit_reserve_number','POST',{'p_company':1,'p_user':review_user,'p_draft':review_draft['id']},admin=True))
print('EINVOICE_CREDIT_ISSUANCE_LOCK_PASS')

assert rest('erp_einvoice_credit_postings',token=a,query='select=draft_id,company_id,total_fils')==[]
deny(lambda:rest('erp_einvoice_credit_postings','POST',{},token=a))
deny(lambda:rest('erp_einvoice_credit_postings','POST',{},admin=True))
deny(lambda:request('/rest/v1/rpc/erp_post_einvoice_credit','POST',{'p_company':1,'p_user':review_user,'p_draft':review_draft['id'],'p_observation':review_draft['id']},admin=True))
print('EINVOICE_CREDIT_POSTING_LOCK_PASS')

deny(lambda:rest('erp_einvoice_credit_check_jobs',admin=True))
deny(lambda:request('/rest/v1/rpc/erp_claim_credit_check','POST',{},admin=True))
print('EINVOICE_CREDIT_WORKER_LOCK_PASS')

deny(lambda:request('/rest/v1/rpc/erp_credit_load_candidate','POST',{'p_company':1,'p_user':review_user,'p_draft':review_draft['id']},admin=True))
print('EINVOICE_CREDIT_WORKFLOW_LOAD_LOCK_PASS')

assert rest('erp_einvoice_credit_issuances',admin=True,query='select=draft_id,status')==[]
deny(lambda:rest('erp_einvoice_credit_issuances',admin=True,query='select=payload'))
print('EINVOICE_CREDIT_STATUS_SAFE_COLUMNS_PASS')

deny(lambda:rest('erp_einvoice_credit_xml_evidence',admin=True,query='select=xml_text'))
deny(lambda:rest('erp_einvoice_credit_xml_evidence',token=a,query='select=observation_id'))
deny(lambda:request('/rest/v1/rpc/erp_record_credit_xml','POST',{'p_company':1,'p_draft':review_draft['id'],'p_xml':'<CreditNote/>','p_sha':'0'*64},admin=True))
print('EINVOICE_CREDIT_XML_EVIDENCE_ACL_PASS')

incoming_list='/rest/v1/rpc/erp_list_incoming_workspace'
deny(lambda:request(incoming_list,'POST',{'p_company':1,'p_user':review_user},token=a))
deny(lambda:request(incoming_list,'POST',{'p_company':1,'p_user':foreign_user},admin=True))
deny(lambda:request(incoming_list,'POST',{'p_company':1,'p_user':review_user},admin=True))
incoming_workspace=request('/rest/v1/rpc/erp_session_live_register','POST',{'p_company':1,'p_register':'incoming'},token=a)
assert incoming_workspace['rows']==[] and incoming_workspace['financial_posted'] is False and incoming_workspace['sync_enabled'] is False
deny(lambda:rest('erp_incoming_documents',token=a))
deny(lambda:rest('erp_incoming_documents',admin=True,query='select=evidence'))
deny(lambda:rest('erp_incoming_grants',admin=True))
deny(lambda:rest('erp_incoming_documents','POST',{},admin=True))
deny(lambda:request('/rest/v1/rpc/erp_incoming_ingest','POST',{'p_company':1,'p_user':review_user,'p_attempt':review_draft['id'],'p_evidence':{}},admin=True))
print('EINVOICE_INCOMING_ACL_PASS')

deny(lambda:request('/rest/v1/rpc/erp_incoming_load_grant','POST',{'p_company':1,'p_user':review_user},admin=True))
deny(lambda:request('/rest/v1/rpc/erp_incoming_ingest_xml','POST',{'p_company':1,'p_user':review_user,'p_attempt':review_draft['id'],'p_meta':{},'p_xml':'<Invoice/>'},admin=True))
print('EINVOICE_INCOMING_XML_ACL_PASS')

for table in ['erp_incoming_vat_reviews','erp_incoming_postings','erp_supplier_payment_entries','erp_supplier_payment_reversals']:
    deny(lambda:rest(table,'POST',{},admin=True))
    deny(lambda:rest(table,token=a))
deny(lambda:request('/rest/v1/rpc/erp_list_supplier_payables','POST',{'p_company':1,'p_user':review_user},admin=True))
assert request('/rest/v1/rpc/erp_session_live_register','POST',{'p_company':1,'p_register':'payables'},token=a)['rows']==[]
deny(lambda:request('/rest/v1/rpc/erp_list_supplier_payables','POST',{'p_company':1,'p_user':foreign_user},admin=True))
print('EINVOICE_INCOMING_ACCOUNTING_ACL_PASS')

deny(lambda:rest('erp_incoming_sync_jobs',admin=True))
deny(lambda:request('/rest/v1/rpc/erp_incoming_claim_sync','POST',{},admin=True))
print('EINVOICE_INCOMING_SCHEDULER_ACL_PASS')

assert request('/rest/v1/rpc/erp_incoming_setup_status','POST',{'p_company':1,'p_user':review_user},admin=True)['state']=='not_connected'
deny(lambda:rest('erp_incoming_auth_attempts',admin=True,query='select=pkce_verifier'))
deny(lambda:request('/rest/v1/rpc/erp_incoming_auth_claim','POST',{'p_hash':'0'*64},admin=True))
print('EINVOICE_INCOMING_CONSENT_ACL_PASS')

# M17: actual local JWT session checks, no hosted login or session changes.
session_rpc='/rest/v1/rpc/erp_current_live_admin_session'
assert request(session_rpc,'POST',{'p_company':1},token=a) is True
assert request(session_rpc,'POST',{'p_company':2},token=a) is False
assert request(session_rpc,'POST',{'p_company':2},token=b) is True
deny(lambda:request(session_rpc,'POST',{'p_company':1}))
deny(lambda:request(session_rpc,'POST',{'p_company':1},admin=True))
deny(lambda:request(session_rpc,'POST',{'p_company':1,'p_user':review_user},token=b))
revoked=provision(f"ci-session-{suffix}@example.com",secrets.token_urlsafe(24),[1])
assert request(session_rpc,'POST',{'p_company':1},token=revoked) is True
request('/auth/v1/logout?scope=local','POST',token=revoked)
try:
    assert request(session_rpc,'POST',{'p_company':1},token=revoked) is False
except ApiError as exc:
    assert exc.status in (401,403)
print('M17_LIVE_SESSION_AUTHORIZATION_PASS')

# M17: stale, still-signed JWTs must not preserve company access or membership.
# These accounts and mutations exist exclusively in the disposable local stack.
scope_token=provision(f"ci-session-scope-{suffix}@example.com",secrets.token_urlsafe(24),[1,2])
scope_uid=request('/auth/v1/user',token=scope_token)['id']
assert request(session_rpc,'POST',{'p_company':1},token=scope_token) is True
assert request(session_rpc,'POST',{'p_company':2},token=scope_token) is True
removed=rest('erp_company_access','DELETE',admin=True,query='user_id=eq.'+scope_uid+'&company_id=eq.2')
assert len(removed)==1
assert request(session_rpc,'POST',{'p_company':2},token=scope_token) is False
assert request(session_rpc,'POST',{'p_company':1},token=scope_token) is True
disabled=rest('erp_members','PATCH',{'active':False},admin=True,query='user_id=eq.'+scope_uid)
assert len(disabled)==1
assert request(session_rpc,'POST',{'p_company':1},token=scope_token) is False
assert request(session_rpc,'POST',{'p_company':2},token=scope_token) is False
for invalid_company in (None,0,-1,2147483647):
    assert request(session_rpc,'POST',{'p_company':invalid_company},token=a) is False
# Ensure the genuine token remains valid but a modified signature is rejected.
jwt_parts=a.split('.')
jwt_parts[2]=('A' if jwt_parts[2][0]!='A' else 'B')+jwt_parts[2][1:]
deny(lambda:request(session_rpc,'POST',{'p_company':1},token='.'.join(jwt_parts)))
assert request(session_rpc,'POST',{'p_company':1},token=a) is True
print('M17_LIVE_SESSION_SCOPE_REVOCATION_PASS')
