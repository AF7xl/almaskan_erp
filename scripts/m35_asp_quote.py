"""Offline quote comparison. All inputs are integer AED fils, no credentials.

A quote is a hypothetical scenario, never authority to sell or activate.
Compare monthly and annual offers with identical taxpayer/document demand.
Prices exclude recoverable VAT; provide nonrecoverable costs in the quote.
No automatic payments, entitlement, partner approval or commitment.
"""
import argparse
import json
from pathlib import Path

STANDARD = 39900
COMPLETE = 44900
MAX = 10**9


def integer(value, low=0, high=MAX):
    if type(value) is not int or not low <= value <= high:
        raise ValueError("Invalid integer quote field")
    return value


def round_half_up(n, d):
    return (n + d // 2) // d


def compare(quote, *, companies, documents_per_company_month, vat_included=True,
            card_payments=True):
    if not isinstance(quote, dict):
        raise ValueError("Quote must be an object")
    fields = {"term_months", "seat_fils_per_term", "credits_per_seat_term",
              "credit_pack_size", "credit_pack_fils", "minimum_seats",
              "setup_fils", "platform_fils_per_term", "credit_pool"}
    if set(quote) != fields:
        raise ValueError("Use exact normalized quote fields")
    if type(vat_included) is not bool or type(card_payments) is not bool:
        raise ValueError("Explicit boolean assumptions required")
    term = integer(quote["term_months"], 1, 12)
    if term not in (1, 12):
        raise ValueError("Monthly or annual proposals only")
    n = integer(companies, 1, 100000)
    docs = integer(documents_per_company_month, 0, 1000000)
    seats = max(n, integer(quote["minimum_seats"], 0, 100000))
    seat_cost = integer(quote["seat_fils_per_term"]) * seats
    included_per_seat = integer(quote["credits_per_seat_term"])
    pack_size = integer(quote["credit_pack_size"], 1)
    pack_price = integer(quote["credit_pack_fils"])
    if type(quote["credit_pool"]) is not bool:
        raise ValueError("Explicit credit pooling terms required")
    if quote["credit_pool"]:
        missing = max(0, n * docs * term - seats * included_per_seat)
        packs = (missing + pack_size - 1) // pack_size
    else:
        missing_per_company = max(0, docs * term - included_per_seat)
        packs = n * ((missing_per_company + pack_size - 1) // pack_size)
    platform = integer(quote["platform_fils_per_term"])
    setup = integer(quote["setup_fils"])
    # No assumption of rollover across terms. Actual cash timing depends on contract.
    recurring = seat_cost + packs * pack_price + platform
    first = recurring + setup
    net = lambda p: round_half_up(p * 100, 105) if vat_included else p
    fee = lambda p: round_half_up(p * 36, 1000) + 100 if card_payments else 0
    budget = net(COMPLETE) - net(STANDARD) - fee(COMPLETE) + fee(STANDARD)
    period_budget = n * term * budget
    return {
        "term_months": term, "active_companies": n, "billed_seats": seats,
        "credit_packs": packs, "term_provider_cost_fils": recurring,
        "first_term_provider_cost_fils": first,
        "first_term_monthly_cost_per_company_fils": (first + n * term - 1) // (n * term),
        "incremental_budget_per_company_month_fils": budget,
        "first_term_upgrade_contribution_fils": period_budget - first,
        "recurring_upgrade_contribution_fils": period_budget - recurring,
        "upgrade_reduces_contribution": first > period_budget,
        "activation_authorized": False,
    }


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("quote", type=Path)
    p.add_argument("--companies", type=int, required=True)
    p.add_argument("--documents", type=int, required=True)
    p.add_argument("--no-output-vat", action="store_true")
    p.add_argument("--bank-transfer", action="store_true")
    a = p.parse_args()
    try:
        if a.quote.stat().st_size > 65536:
            raise ValueError("Quote too large")
        quote = json.loads(a.quote.read_text(encoding="utf-8"))
        result = compare(quote, companies=a.companies,
                         documents_per_company_month=a.documents,
                         vat_included=not a.no_output_vat,
                         card_payments=not a.bank_transfer)
    except (OSError, ValueError, TypeError):
        p.exit(2, "QUOTE_REVIEW_STOPPED: invalid or incomplete normalized quote.\n")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
