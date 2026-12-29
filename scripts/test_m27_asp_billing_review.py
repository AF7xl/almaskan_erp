import copy
import unittest

from m27_asp_billing_review import reconcile


def fixture():
    org = {"organization": "fixture_org"}
    return {**org, "mode": "sandbox_fixture", "currency": "AED", "provider": "wafeq",
            "month": "2026-12-01", "opening_wallet_credits": 3,
            "observed_closing_wallet_credits": 131,
            "taxpayers": [{**org, "taxpayer": "tax_a", "company": "company_a",
                           "seat_state": "active", "seat_cost_fils": 8900, "included_credits": 15},
                          {**org, "taxpayer": "tax_b", "company": "company_b",
                           "seat_state": "active", "seat_cost_fils": 8900, "included_credits": 15}],
            "documents": [{**org, "document": "doc_1", "taxpayer": "tax_a", "direction": "inbound",
                           "billing_state": "charged"},
                          {**org, "document": "doc_2", "taxpayer": "tax_b", "direction": "outbound",
                           "billing_state": "charged"},
                          {**org, "document": "doc_3", "taxpayer": "tax_b", "direction": "outbound",
                           "billing_state": "not_charged"}],
            "receipts": [{**org, "reference": "pay_a", "taxpayer": "tax_a", "currency": "AED",
                          "state": "settled", "kind": "payment", "amount_fils": 12000},
                         {**org, "reference": "pay_b", "taxpayer": "tax_b", "currency": "AED",
                          "state": "settled", "kind": "payment", "amount_fils": 12000}],
            "packs": [{**org, "reference": "pack_1", "currency": "AED", "credits": 100,
                       "amount_fils": 3500}]}


class ReviewTest(unittest.TestCase):
    def test_exact_reconciliation(self):
        result = reconcile(fixture())
        self.assertTrue(result["reconciled"])
        self.assertEqual(result["documents"], 2)
        self.assertEqual(result["expected_wallet_credits"], 131)
        self.assertEqual(result["seat_cost_fils"], 17800)
        self.assertEqual(result["cash_difference_fils"], 2700)
        self.assertFalse(result["activation_authorized"])
        self.assertEqual([r["documents"] for r in result["taxpayers"]], [1, 1])

    def test_funding_and_wallet_and_unknown_are_blockers(self):
        data = fixture()
        data["receipts"] = []
        data["observed_closing_wallet_credits"] = 0
        data["documents"][0]["billing_state"] = "unresolved"
        result = reconcile(data)
        self.assertFalse(result["reconciled"])
        self.assertEqual(set(result["review_flags"]), {"wallet_mismatch", "unresolved_documents", "organization_funding_shortfall"})

    def test_duplicate_evidence_fails_closed(self):
        for key in ("taxpayers", "documents", "receipts", "packs"):
            data = fixture()
            data[key].append(copy.deepcopy(data[key][0]))
            with self.subTest(key=key), self.assertRaises(ValueError):
                reconcile(data)

    def test_cross_org_and_unknown_taxpayer_rejected(self):
        for key in ("taxpayers", "documents", "receipts", "packs"):
            data = fixture()
            data[key][0]["organization"] = "other_org"
            with self.subTest(key=key), self.assertRaises(ValueError):
                reconcile(data)
        for key in ("documents", "receipts"):
            data = fixture()
            data[key][0]["taxpayer"] = "other_taxpayer"
            with self.subTest(key=key), self.assertRaises(ValueError):
                reconcile(data)

    def test_ambiguous_binding(self):
        data = fixture()
        data["taxpayers"][1]["company"] = "company_a"
        with self.assertRaises(ValueError):
            reconcile(data)

    def test_mode_currency_date_and_amount_guards(self):
        for key, bad in (("mode", "live"), ("currency", "USD"), ("month", "2026-12-12")):
            data = fixture()
            data[key] = bad
            with self.subTest(key=key), self.assertRaises(ValueError):
                reconcile(data)
        for bad in (-1, True, 8.9, "8900"):
            data = fixture()
            data["taxpayers"][0]["seat_cost_fils"] = bad
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                reconcile(data)

    def test_unsettled_payment_does_not_count(self):
        data = fixture()
        data["receipts"][0]["state"] = "pending"
        with self.assertRaises(ValueError):
            reconcile(data)

    def test_refund_binding_and_amount(self):
        data = fixture()
        refund = {**data["receipts"][0], "reference": "refund_a", "kind": "refund",
                  "payment_reference": "pay_a", "amount_fils": 1000}
        data["receipts"].append(refund)
        self.assertEqual(reconcile(data)["cash_difference_fils"], 1700)
        for change in ({"taxpayer": "tax_b"}, {"payment_reference": "unknown"}, {"amount_fils": 12001}):
            bad = copy.deepcopy(data)
            bad["receipts"][-1].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                reconcile(bad)
        data["receipts"].append({**refund, "reference": "refund_a2", "amount_fils": 11501})
        with self.assertRaises(ValueError):
            reconcile(data)


if __name__ == "__main__":
    unittest.main()
