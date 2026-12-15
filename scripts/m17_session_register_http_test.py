"""Real JWT tests for temporary M17 register candidate; local CI only."""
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
        raise ApiError(exc.code) from None

def deny(fn, statuses=(401, 403)):
    try:
        fn()
    except ApiError as exc:
        assert exc.status in statuses, exc
        return
    raise AssertionError("Unauthorized request accepted")

def provision(company):
    email = f"ci-m17-http-{uuid.uuid4().hex}@example.com"
    password = secrets.token_urlsafe(24)
    uid = request("/auth/v1/admin/users", data={"email": email, "password": password,
                  "email_confirm": True}, admin=True)["id"]
    request("/rest/v1/erp_members", data={"user_id": uid, "company_id": 1,
                "display_name": "Synthetic M17 reviewer", "role": "admin"}, admin=True)
    request("/rest/v1/erp_company_access", data={"user_id": uid, "company_id": company}, admin=True)
    token = request("/auth/v1/token?grant_type=password", data={"email": email,
                    "password": password})["access_token"]
    return uid, token

rpc = "/rest/v1/rpc/erp_session_live_register"
def read(company, register, token=None, admin=False, extra=None):
    return request(rpc, data={"p_company": company, "p_register": register, **(extra or {})},
                   token=token, admin=admin)

a_id, a = provision(1)
b_id, b = provision(2)
# Schema reload is asynchronous. Retry only the initial positive lookup on 404.
for attempt in range(15):
    try:
        assert read(1, "outgoing", a)["company_id"] == 1
        break
    except ApiError as exc:
        if exc.status != 404 or attempt == 14:
            raise
        time.sleep(1)
for uid, token, own, other in ((a_id,a,1,2),(b_id,b,2,1)):
    for register in ("outgoing","credit","incoming","payables"):
        result = read(own, register, token)
        assert result["company_id"] == own and result["environment"] == "live"
        assert result.get("send_enabled", False) is False
        for field in ("rows","originals","plans"):
            assert all(row["company_id"] == own for row in result.get(field, []))
        deny(lambda: read(other, register, token))
    deny(lambda: read(own, "erp_live_claim_submission", token), (400,))
    deny(lambda: read(own, "outgoing", token, extra={"p_user": b_id if own == 1 else a_id}), (400,404))
    deny(lambda: request("/rest/v1/rpc/erp_list_live_submission_status",
                         data={"p_company": own, "p_user": uid}, token=token), (401,403,404))
    deny(lambda: request("/rest/v1/rpc/erp_live_claim_submission",
                         data={"p_company": own, "p_id": str(uuid.uuid4()), "p_user": uid},
                         token=token), (401,403,404))
deny(lambda: read(1,"outgoing"), (401,403,404))
deny(lambda: read(1,"outgoing",admin=True), (401,403,404))
# Real JWT negative tests for every installed but locked accounting mutation.
# Use matching signatures and plausible synthetic values, not malformed input.
synthetic = str(uuid.uuid4())
commands = {
    "erp_session_supplier_payment": {"p_document":synthetic,"p_request":synthetic,"p_amount":100,"p_date":"2026-12-01","p_reference":"CI lock test"},
    "erp_session_supplier_reversal": {"p_payment":synthetic,"p_reason":"CI lock test"},
    "erp_session_incoming_review": {"p_document":synthetic,"p_hash":"0"*64,"p_decision":"excluded","p_reason":"CI lock test","p_project":None},
    "erp_session_incoming_vat": {"p_document":synthetic,"p_hash":"0"*64,"p_recoverable":0,"p_reference":"CI lock test","p_supply":True,"p_period":False,"p_payment":False},
    "erp_session_incoming_expense": {"p_document":synthetic,"p_hash":"0"*64,"p_kind":"admin","p_description":"CI lock test","p_allocations":[]},
}
for name, payload in commands.items():
    endpoint = "/rest/v1/rpc/" + name
    args = {"p_company":1,"p_confirmed":True,**payload}
    deny(lambda: request(endpoint,data=args,token=a),(401,403,404))
    deny(lambda: request(endpoint,data=args,token=b),(401,403,404))
    deny(lambda: request(endpoint,data=args),(401,403,404))
    deny(lambda: request(endpoint,data=args,admin=True),(401,403,404))
    deny(lambda: request(endpoint,data={**args,"p_user":b_id},token=a),(400,401,403,404))
print("M17_INSTALLED_MUTATIONS_HTTP_LOCK_PASS")
parts = a.split(".")
parts[2] = ("A" if parts[2][0] != "A" else "B") + parts[2][1:]
deny(lambda: read(1,"outgoing",".".join(parts)))
request("/rest/v1/erp_members?user_id=eq."+a_id, method="PATCH", data={"active": False}, admin=True)
deny(lambda: read(1,"outgoing",a))
request("/auth/v1/logout?scope=local", token=b)
deny(lambda: read(2,"outgoing",b))
print("M17_SESSION_BOUND_REGISTER_HTTP_PASS")
