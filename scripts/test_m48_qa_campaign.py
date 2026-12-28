import unittest
from unittest.mock import patch
from m48_qa_campaign import API, amounts, vat

class CampaignTests(unittest.TestCase):
    def test_formula(self):
        self.assertEqual(amounts(1,0,0),(6,44,26400,33000,1650))
        self.assertEqual(vat(10),1)
        for i in range(1,51):
            for c in range(10):
                for p in range(10):
                    q,u,cost,net,tax=amounts(i,c,p)
                    self.assertEqual(cost,q*u*100)
                    self.assertEqual(net*4,cost*5)
                    self.assertEqual(tax*20,net)
    def test_seeded_cases_are_reproducible_and_vary(self):
        values=[amounts(11,0,i,59) for i in range(50)]
        self.assertEqual(values,[amounts(11,0,i,59) for i in range(50)])
        self.assertNotEqual(values,[amounts(11,0,i,60) for i in range(50)])
        self.assertGreater(len(set(values)),45)
        for q,u,cost,net,tax in values:
            self.assertEqual(cost,q*u*100)
            self.assertEqual(net*4,cost*5)
            self.assertEqual(tax*20,net)

    def test_refuses_external_and_non_ci(self):
        for url in ('https://example.com','http://127.0.0.1:54321/path','http://user@localhost:54321','http://localhost:54322'):
            with patch.dict('os.environ',{'GITHUB_ACTIONS':'true','INFIT_DISPOSABLE_QA':'1'}):
                with self.assertRaises(RuntimeError): API({'API_URL':url})
        with patch.dict('os.environ',{'GITHUB_ACTIONS':'false','INFIT_DISPOSABLE_QA':'1'}):
            with self.assertRaises(RuntimeError): API({'API_URL':'http://localhost:54321'})
