"""Offline ASP billing reconciliation. No network, provider credentials or payments.

Accepts an operator-reviewed normalized batch, not raw provider exports. All
amounts are integer AED fils; the test price is not a commercial agreement.
The report must not be used to activate, suspend or charge a taxpayer.
"""
import argparse
from datetime import date
import json
import re
from pathlib import Path

MAX_ROWS = 100_000
MAX_FILS = 10**12
ID = re.compile(r"[A-Za-z0-9_-]{1,100}\Z")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def integer(value, maximum=MAX_FILS):
    require(type(value) is int and 0 <= value <= maximum, "Invalid nonnegative integer")
    return value


def ident(value):
    require(isinstance(value, str) and ID.fullmatch(value), "Invalid opaque reference")
    return value


def rows(value):
    require(isinstance(value, list) and len(value) <= MAX_ROWS, "Invalid batch rows")
    return value


def unique_index(items, key):
    indexed = {}
    for item in rows(items):
        require(isinstance(item, dict), "Invalid batch record")
        ref = ident(item.get(key))
        require(ref not in indexed, "Duplicate reference; reconcile source before import")
        indexed[ref] = item
    return indexed


def reconcile(batch):
    require(isinstance(batch, dict) and batch.get("mode") == "sandbox_fixture", "Synthetic review only")
    require(batch.get("currency") == "AED", "AED only")
    period = date.fromisoformat(batch["month"])
    require(period.day == 1 and period.isoformat() == batch["month"], "Use a calendar month start")
    require(batch.get("provider") == "wafeq", "Unknown provider")
    org = ident(batch["organization"])
    # An explicit verified mapping is mandatory; invoices cannot invent a tenant.
    accounts = unique_index(batch["taxpayers"], "taxpayer")
    companies = set()
    summary = {}
    for taxpayer, row in accounts.items():
        company = ident(row["company"])
        require(company not in companies, "Ambiguous taxpayer to company mapping")
        companies.add(company)
        require(row["organization"] == org, "Wrong organization")
        require(row["seat_state"] in ("active", "inactive"), "Unknown seat state")
        cost = integer(row["seat_cost_fils"])
        included = integer(row["included_credits"], MAX_ROWS)
        summary[taxpayer] = {"company": company, "seat_state": row["seat_state"],
                             "seat_cost_fils": cost, "included_credits": included,
                             "documents": 0, "customer_receipts_fils": 0,
                             "customer_refunds_fils": 0}
    # One successful provider document consumes one shared wallet credit.
    # Pending/rejected/unknown outcomes are not assumed to be free or final;
    # unresolved documents block a reconciled result.
    unresolved = 0
    for document in unique_index(batch["documents"], "document").values():
        require(document["organization"] == org, "Wrong document organization")
        taxpayer = ident(document["taxpayer"])
        require(taxpayer in summary, "Unknown taxpayer")
        require(document["direction"] in ("inbound", "outbound"), "Unknown direction")
        state = document["billing_state"]
        require(state in ("charged", "not_charged", "unresolved"), "Unknown billing evidence")
        if state == "charged":
            summary[taxpayer]["documents"] += 1
        elif state == "unresolved":
            unresolved += 1
    # Only independent settled receipt evidence contributes. No ERP access
    # entitlement follows from the presence of these review records.
    receipts = unique_index(batch["receipts"], "reference")
    refunds_by_payment = {}
    for receipt in receipts.values():
        taxpayer = ident(receipt["taxpayer"])
        require(taxpayer in summary and receipt["organization"] == org, "Unbound receipt")
        require(receipt["currency"] == "AED" and receipt["state"] == "settled", "Unverified receipt")
        require(receipt["kind"] in ("payment", "refund"), "Unknown receipt kind")
        amount = integer(receipt["amount_fils"])
        require(amount > 0, "Zero receipt")
        if receipt["kind"] == "payment":
            require(receipt.get("payment_reference") is None, "Unexpected payment reference")
            summary[taxpayer]["customer_receipts_fils"] += amount
        else:
            payment_ref = ident(receipt.get("payment_reference"))
            payment = receipts.get(payment_ref)
            require(payment and payment["kind"] == "payment" and payment["taxpayer"] == taxpayer,
                    "Refund is not bound to original payment")
            summary[taxpayer]["customer_refunds_fils"] += amount
            refunds_by_payment[payment_ref] = refunds_by_payment.get(payment_ref, 0) + amount
    for ref, total in refunds_by_payment.items():
        require(total <= receipts[ref]["amount_fils"], "Refund exceeds original receipt")
    packs = unique_index(batch["packs"], "reference")
    credits = cost = 0
    for pack in packs.values():
        require(pack["organization"] == org and pack["currency"] == "AED", "Unbound pack")
        count = integer(pack["credits"], MAX_ROWS)
        require(count > 0, "Empty pack")
        credits += count
        cost += integer(pack["amount_fils"])
    opening = integer(batch["opening_wallet_credits"], MAX_ROWS)
    closing = integer(batch["observed_closing_wallet_credits"], MAX_ROWS)
    used = sum(x["documents"] for x in summary.values())
    included = sum(x["included_credits"] for x in summary.values())
    expected = opening + included + credits - used
    seat_cost = sum(x["seat_cost_fils"] for x in summary.values())
    paid = sum(x["customer_receipts_fils"] - x["customer_refunds_fils"] for x in summary.values())
    flags = []
    if expected < 0 or closing != expected:
        flags.append("wallet_mismatch")
    if unresolved:
        flags.append("unresolved_documents")
    if paid < seat_cost + cost:
        flags.append("organization_funding_shortfall")
    # Shared pack purchases are organization-level cash costs, not allocated
    # expenses or profit. Never invent per-customer credit prices from them.
    return {"mode": "sandbox_fixture", "month": batch["month"], "currency": "AED",
            "taxpayers": list(summary.values()), "documents": used,
            "unresolved_documents": unresolved, "expected_wallet_credits": expected,
            "observed_wallet_credits": closing, "seat_cost_fils": seat_cost,
            "pack_cost_fils": cost, "net_customer_receipts_fils": paid,
            "cash_difference_fils": paid - seat_cost - cost,
            "review_flags": flags, "reconciled": not flags,
            "activation_authorized": False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fixture", type=Path)
    args = parser.parse_args()
    try:
        require(args.fixture.stat().st_size <= 20_000_000, "Fixture too large")
        result = reconcile(json.loads(args.fixture.read_text(encoding="utf-8")))
    except (ValueError, TypeError, KeyError, OSError):
        raise SystemExit("ASP_REVIEW_BLOCKED: invalid or conflicting synthetic evidence")
    print(json.dumps(result, indent=2))
    if not result["reconciled"]:
        raise SystemExit(2)


if __name__ == "__main__":
    main()
