import unittest
from m35_asp_quote import compare


def quote(**changes):
    return dict(term_months=1, seat_fils_per_term=8900,
                credits_per_seat_term=15, credit_pack_size=100,
                credit_pack_fils=3500, minimum_seats=0, setup_fils=0,
                platform_fils_per_term=0, credit_pool=True) | changes


class QuoteTests(unittest.TestCase):
    def test_pooled_pack_rounding_and_negative_contribution(self):
        r = compare(quote(), companies=10, documents_per_company_month=100)
        self.assertEqual(r["credit_packs"], 9)
        self.assertEqual(r["term_provider_cost_fils"], 120500)
        self.assertEqual(r["first_term_monthly_cost_per_company_fils"], 12050)
        self.assertEqual(r["first_term_upgrade_contribution_fils"], -74680)
        self.assertTrue(r["upgrade_reduces_contribution"])
        self.assertFalse(r["activation_authorized"])

    def test_nonpooled_minimum_and_setup(self):
        r = compare(quote(credit_pool=False, minimum_seats=10, setup_fils=1000),
                    companies=3, documents_per_company_month=16)
        self.assertEqual(r["billed_seats"], 10)
        self.assertEqual(r["credit_packs"], 3)
        self.assertEqual(r["first_term_provider_cost_fils"], 100500)

    def test_annual_no_credit_pack_and_setup(self):
        r = compare(quote(term_months=12, seat_fils_per_term=89000,
                          credits_per_seat_term=1000),
                    companies=2, documents_per_company_month=80)
        self.assertEqual(r["credit_packs"], 0)
        self.assertEqual(r["first_term_monthly_cost_per_company_fils"], 7417)
        self.assertLess(r["recurring_upgrade_contribution_fils"], 0)

    def test_hypothetical_negotiated_terms(self):
        r = compare(quote(seat_fils_per_term=3000, credits_per_seat_term=100),
                    companies=10, documents_per_company_month=100)
        self.assertEqual(r["first_term_upgrade_contribution_fils"], 15820)
        self.assertFalse(r["upgrade_reduces_contribution"])

    def test_invalid_and_missing_fields(self):
        for q in [quote(credit_pool="yes"), quote(seat_fils_per_term=-1),
                  quote(credit_pack_size=0), quote(term_months=6),
                  quote(minimum_seats=True), quote(extra=1), {}]:
            with self.subTest(q=q), self.assertRaises(ValueError):
                compare(q, companies=1, documents_per_company_month=1)
        with self.assertRaises(ValueError):
            compare(quote(), companies=0, documents_per_company_month=1)


if __name__ == "__main__":
    unittest.main()
