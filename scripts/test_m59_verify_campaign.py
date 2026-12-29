import copy
import unittest
from m59_verify_campaign import verify

class EvidenceTest(unittest.TestCase):
    def test_complete_and_partial(self):
        counts=dict(customers=2,projects=4,estimates=4,quotes=4,purchase_orders=4,
                    tax_invoices=4,receipts=4,expenses=4,statements=2,
                    financial_reports=1,isolation_checks=24,isolation_write_checks=8,
                    einvoice_register_checks=4)
        report=dict(requested=dict(users=2,customers_per_user=2,projects_per_customer=2,seed=59),
                    status="pass",provisioned=2,parallel_read_checks=2,
                    tenants=[dict(tenant=i,status="pass",counts=counts.copy()) for i in (1,2)],
                    totals={k:2*v for k,v in counts.items()})
        self.assertTrue(verify(report,2,2,2,59))
        for change in (
            lambda r:r["tenants"].pop(),
            lambda r:r["tenants"][0]["counts"].pop("isolation_write_checks"),
            lambda r:r["tenants"][0].update(tenant=2),
            lambda r:r["totals"].update(receipts=7),
            lambda r:r["requested"].update(seed=60),
            lambda r:r.update(status="blocked")):
            invalid=copy.deepcopy(report);change(invalid)
            with self.assertRaises(ValueError):
                verify(invalid,2,2,2,59)
