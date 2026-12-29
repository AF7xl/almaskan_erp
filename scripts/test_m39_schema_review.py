import unittest
from pathlib import Path
from m39_schema_review import assemble,SOURCES,digest

class ReviewPackageContract(unittest.TestCase):
    def test_exact_sources_and_no_sandbox_payment_fixture(self):
        root=Path(__file__).resolve().parent.parent
        sql,hashes=assemble(root)
        self.assertEqual(set(hashes),set(SOURCES))
        for source in SOURCES:
            self.assertEqual(hashes[source],digest((root/source).read_bytes()))
        self.assertIn(b"insert into erp_private.registration_gate values(true,false);",sql)
        self.assertIn(b"insert into erp_private.launch_pilot_gate values(true,false,date '2027-01-11');",sql)
        self.assertNotIn(b"stripe_test_bindings",sql)
        self.assertNotIn(b"apply_stripe_test_invoice",sql)
        self.assertTrue(sql.endswith(b"commit;\n"))
if __name__=="__main__":
    unittest.main()
