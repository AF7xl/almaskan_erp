"""Durable direct-account Stripe sandbox event worker; never connects to hosted ERP.

Receive signed test events, persist minimal receipts, retrieve canonical evidence,
resolve immutable local company bindings, and post once via the existing ledger.
Run one worker per private inbox. No live key, customer PII, or hosted DB allowed.
"""
import argparse
from contextlib import closing
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import time

from m22_stripe_sandbox import (
    API_VERSION, MAX_BODY, identifier, plain_object, provider_client, test_key,
    verify_event,
)
from m22_stripe_to_erp_local import canonical_payment, local_stack, post_local

PAYMENT = {"invoice.paid", "invoice.payment_succeeded"}
CHECKOUT = {"checkout.session.completed", "checkout.session.async_payment_succeeded",
            "checkout.session.async_payment_failed"}
REVIEW = {"invoice.payment_failed", "invoice.voided", "invoice.payment_action_required",
          "customer.subscription.created", "customer.subscription.updated",
          "customer.subscription.deleted", "customer.subscription.paused",
          "customer.subscription.resumed", "charge.refunded", "charge.dispute.created",
          "radar.early_fraud_warning.created"}
SUPPORTED = PAYMENT | CHECKOUT | REVIEW


def open_queue(path):
    path = Path(path).expanduser().resolve()
    path.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(path, os.O_CREAT | os.O_RDWR, 0o600)
    os.close(fd)
    if os.name != "nt" and path.stat().st_mode & 0o077:
        raise ValueError("Private inbox required")
    conn = sqlite3.connect(path, timeout=15)
    conn.execute("PRAGMA journal_mode=DELETE")
    conn.execute("PRAGMA synchronous=FULL")
    conn.execute("""CREATE TABLE IF NOT EXISTS receipts(
        id TEXT PRIMARY KEY, kind TEXT NOT NULL, object_id TEXT NOT NULL,
        received INTEGER NOT NULL, state TEXT NOT NULL DEFAULT 'queued',
        attempts INTEGER NOT NULL DEFAULT 0, next_attempt INTEGER NOT NULL DEFAULT 0,
        customer TEXT, company INTEGER,
        CHECK(state IN ('queued','retry','posted','duplicate','review','observed','resolved')))""")
    conn.execute("""CREATE TABLE IF NOT EXISTS resolutions(
        id TEXT PRIMARY KEY REFERENCES receipts(id), resolved_at INTEGER NOT NULL,
        reason TEXT NOT NULL CHECK(reason IN ('provider_verified','unrelated_event','test_retired')))""")
    conn.commit()
    return conn


def event_identity(event):
    if (not isinstance(event, dict) or event.get("object") != "event"
            or event.get("livemode") is not False or event.get("account")):
        raise ValueError("Direct test event required")
    eid = identifier(event.get("id"), "evt_")
    kind = event.get("type")
    if not isinstance(kind, str):
        raise ValueError("Event type required")
    if kind not in SUPPORTED:
        return eid, kind, None
    data = event.get("data")
    obj = data.get("object") if isinstance(data, dict) else None
    if not isinstance(obj, dict):
        raise ValueError("Snapshot object required")
    prefix = ("in_" if kind.startswith("invoice.") else
              "sub_" if kind.startswith("customer.subscription.") else
              "cs_test_" if kind.startswith("checkout.") else
              "dp_" if kind == "charge.dispute.created" else
              "issfr_" if kind == "radar.early_fraud_warning.created" else "ch_")
    return eid, kind, identifier(obj.get("id"), prefix)


def accept(conn, sdk, body, signature, secret):
    try:
        event = verify_event(sdk, body, signature, secret)
    except Exception:
        raise ValueError("Invalid webhook signature or envelope") from None
    eid, kind, oid = event_identity(event)
    if oid is None:
        return "ignored"
    with conn:
        conn.execute("BEGIN IMMEDIATE")
        prior = conn.execute("SELECT kind,object_id FROM receipts WHERE id=?", (eid,)).fetchone()
        if prior:
            if prior != (kind, oid):
                raise ValueError("Conflicting webhook replay")
            return "duplicate"
        conn.execute("INSERT INTO receipts(id,kind,object_id,received) VALUES(?,?,?,?)",
                     (eid, kind, oid, int(time.time())))
    return "queued"


def lookup_local(config, customer):
    args = local_stack(config) + ["-v", "customer=" + identifier(customer, "cus_")]
    sql = """select json_build_object('company',company_id,'customer',customer_id,
        'subscription',subscription_id,'price',price_id,'amount_fils',coalesce((to_jsonb(b)->>'amount_fils')::int,39900))
        from erp_private.stripe_test_bindings b where customer_id=:'customer';"""
    result = subprocess.run(args, input=sql, text=True, capture_output=True, timeout=30)
    if result.returncode:
        raise RuntimeError("Local binding lookup unavailable")
    return json.loads(result.stdout) if result.stdout.strip() else None


def canonical_customer(api, kind, snapshot, oid):
    # Re-fetch mutable resources instead of trusting caller-provided metadata.
    if kind.startswith("invoice."):
        obj = api.Invoice.retrieve(oid)
    elif kind.startswith("customer.subscription."):
        obj = api.Subscription.retrieve(oid)
    elif kind.startswith("checkout."):
        obj = api.checkout.Session.retrieve(oid)
    elif kind in {"charge.dispute.created", "radar.early_fraud_warning.created"}:
        # Re-retrieved event is provider-authenticated; resolve its charge.
        oid = identifier(snapshot.get("charge"), "ch_")
        obj = api.Charge.retrieve(oid)
    else:
        obj = api.Charge.retrieve(oid)
    if obj.get("id") != oid or obj.get("livemode") is not False:
        raise ValueError("Canonical resource mismatch")
    customer = identifier(obj.get("customer"), "cus_")
    if snapshot.get("customer") not in (None, customer):
        raise ValueError("Customer mismatch")
    return customer


def process(conn, api, retrieve_event, lookup, post, *, limit=100, now=None):
    """Process only durable verified receipts; restart/replay relies on SQL dedupe.

    Review events are retained for an operator; they never change access.
    All observed risk for a company pauses automatic posting to that company.
    Unidentified review events pause ALL posting until investigated.
    """
    if type(limit) is not int or not 1 <= limit <= 1000:
        raise ValueError("Invalid batch limit")
    now = int(time.time()) if now is None else now
    counts = {key: 0 for key in ("posted","duplicate","review","observed","retry")}
    # A SQLite write lock serializes selection, provider inspection and posting.
    # If the process dies after SQL commits but before the receipt updates,
    # the same immutable payment/event is replayed, not a second entitlement.
    for _ in range(limit):
        with conn:
            conn.execute("BEGIN IMMEDIATE")
            row = conn.execute("""SELECT id,kind,object_id,attempts FROM receipts
                WHERE state IN ('queued','retry') AND next_attempt<=?
                ORDER BY CASE WHEN kind IN ('invoice.paid','invoice.payment_succeeded') THEN 1 ELSE 0 END,
                received,id LIMIT 1""", (now,)).fetchone()
            if not row:
                break
            eid, kind, oid, attempts = row
            state, customer, company = "review", None, None
            try:
                event = retrieve_event(eid)
                if event_identity(event) != (eid, kind, oid):
                    raise ValueError("Receipt/provider identity mismatch")
                snapshot = event["data"]["object"]
                customer = canonical_customer(api, kind, snapshot, oid)
                binding = lookup(customer)
                if not binding or binding.get("customer") != customer:
                    raise ValueError("Unbound customer")
                company = binding.get("company")
                if type(company) is not int or company <= 2:
                    raise ValueError("Invalid local company binding")
                if kind in PAYMENT:
                    # Unknown risk, queued risk, or reviewed risk blocks payment
                    # conservatively. No automatic release of a billing hold.
                    blocked = conn.execute("""SELECT 1 FROM receipts WHERE
                        ((kind NOT IN ('invoice.paid','invoice.payment_succeeded')
                          AND state IN ('queued','retry'))
                         OR (state='review' AND (customer IS NULL OR customer=?)))
                        AND id<>? LIMIT 1""", (customer,eid)).fetchone()
                    if blocked:
                        state = "retry"
                    else:
                        amount=binding.get("amount_fils",39900)
                        if type(amount) is not int or amount not in (39900,44900):
                            raise ValueError("Unapproved binding amount")
                        if amount==44900:
                            evidence=canonical_payment(api,oid,customer,binding["subscription"],binding["price"],expected_amount=amount)
                        else:
                            evidence=canonical_payment(api,oid,customer,binding["subscription"],binding["price"])
                        state = post(eid, evidence)
                        if state not in ("posted","duplicate"):
                            raise RuntimeError("Ledger did not confirm write")
                elif kind in CHECKOUT and kind != "checkout.session.async_payment_failed":
                    # Checkout return and completion are not payment evidence.
                    state = "observed"
                elif kind in {"customer.subscription.created", "customer.subscription.updated",
                              "customer.subscription.resumed"}:
                    subscription = api.Subscription.retrieve(oid)
                    # Typical active subscription updates must not block renewals,
                    # but unexpected subscriptions/status/amounts require review.
                    items = subscription.get("items") or {}
                    entries = items.get("data")
                    if (oid == binding["subscription"] and subscription.get("id") == oid
                        and subscription.get("livemode") is False
                        and subscription.get("customer") == customer
                        and subscription.get("status") in ("active","trialing")
                        and subscription.get("cancel_at_period_end") is False
                        and items.get("has_more") is False
                        and isinstance(entries,list) and len(entries) == 1
                        and (entries[0].get("price") or {}).get("id") == binding["price"]
                        and type(entries[0].get("quantity")) is int and entries[0]["quantity"] == 1):
                        state = "observed"
            except (ValueError, KeyError, TypeError):
                state = "review"
            except Exception:
                state = "retry"
            delay = min(3600, 2 ** min(attempts + 1, 12))
            conn.execute("""UPDATE receipts SET state=?,customer=?,company=?,
                attempts=attempts+1,next_attempt=? WHERE id=?""",
                (state,customer,company,now+delay if state=="retry" else 0,eid))
            counts[state] += 1
    return counts


def resolve_review(conn, eid, reason):
    """Record operator-reviewed sandbox disposition; never releases ERP holds."""
    identifier(eid,"evt_")
    if reason not in ("provider_verified","unrelated_event","test_retired"):
        raise ValueError("Reviewed disposition required")
    with conn:
        conn.execute("BEGIN IMMEDIATE")
        row = conn.execute("SELECT state FROM receipts WHERE id=?",(eid,)).fetchone()
        if row != ("review",):
            raise ValueError("Only existing review receipts can be resolved")
        conn.execute("INSERT INTO resolutions VALUES(?,?,?)",(eid,int(time.time()),reason))
        conn.execute("UPDATE receipts SET state='resolved' WHERE id=?",(eid,))


def handler(conn, sdk, secret):
    class Receiver(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass  # No raw events, signatures, URLs or keys in logs.
        def do_POST(self):
            if self.path != "/stripe/webhook":
                self.send_error(404)
                return
            self.connection.settimeout(10)
            try:
                size = int(self.headers.get("Content-Length", ""))
                if not 0 < size <= MAX_BODY or self.headers.get("Transfer-Encoding"):
                    raise ValueError("Invalid size")
                body = self.rfile.read(size)
                if len(body) != size:
                    raise ValueError("Incomplete body")
                accept(conn,sdk,body,self.headers.get("Stripe-Signature"),secret)
            except (ValueError, TypeError):
                self.send_error(400)
                return
            except Exception:
                self.send_error(503)
                return
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"ok")
    return Receiver


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("receive","drain","status","review","resolve"))
    parser.add_argument("--inbox", required=True)
    parser.add_argument("--event")
    parser.add_argument("--reason", choices=("provider_verified","unrelated_event","test_retired"))
    parser.add_argument("--confirm-reviewed-sandbox", action="store_true")
    args = parser.parse_args()
    with closing(open_queue(args.inbox)) as conn:
        if args.action == "resolve":
            if not args.confirm_reviewed_sandbox:
                raise ValueError("Explicit review confirmation required")
            resolve_review(conn,args.event,args.reason)
            print("Sandbox review disposition recorded; no ERP hold changed.")
            return
        if args.action == "status":
            print(json.dumps(dict(conn.execute("SELECT state,count(*) FROM receipts GROUP BY state"))))
            return
        if args.action == "review":
            # Private operator terminal only; no raw payload or credentials.
            rows = conn.execute("""SELECT id,kind,company,attempts FROM receipts
                WHERE state='review' ORDER BY received,id LIMIT 100""")
            print(json.dumps([dict(zip(("event","kind","company","attempts"),r)) for r in rows]))
            return
        import stripe
        key = test_key(os.environ.get("STRIPE_TEST_SECRET_KEY"))
        if args.action == "receive":
            secret = os.environ.get("STRIPE_TEST_WEBHOOK_SECRET","")
            if not secret.startswith("whsec_"):
                raise ValueError("Sandbox webhook secret required")
            with HTTPServer(("127.0.0.1",8766),handler(conn,stripe,secret)) as server:
                print("Local sandbox receipt listener on port 8766",flush=True)
                server.serve_forever()
        else:
            cfg = json.load(sys.stdin)
            local_stack(cfg)
            api = provider_client(stripe,key)
            client = stripe.StripeClient(key,stripe_version=API_VERSION)
            print(json.dumps(process(conn,api,
                lambda eid:plain_object(client.v1.events.retrieve(eid)),
                lambda customer:lookup_local(cfg,customer),
                lambda eid,evidence:post_local(cfg,eid,evidence))))


if __name__ == "__main__":
    try:
        main()
    except Exception:
        raise SystemExit("Sandbox event worker refused or failed. Review privately.")
