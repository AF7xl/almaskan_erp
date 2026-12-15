import copy
import unittest
from m22_stripe_evidence import assess

class EvidenceTest(unittest.TestCase):
    def setUp(self):
        self.invoice={"object":"invoice","id":"in_synthetic","customer":"cus_synthetic",
            "status":"paid","currency":"aed","amount_paid":39900,"amount_remaining":0,"livemode":False}
        self.event={"object":"event","id":"evt_synthetic","type":"invoice.payment_succeeded",
            "livemode":False,"data":{"object":copy.deepcopy(self.invoice)}}
        self.binding={"customer":"cus_synthetic","company_id":123}

    def check(self):
        return assess(self.event,self.invoice,self.binding)

    def test_valid_evidence_is_review_only(self):
        self.assertEqual(self.check(),{"decision":"review_payment","event_id":"evt_synthetic",
            "payment_reference":"stripe:in_synthetic","company_id":123,"amount_fils":39900})
        self.event["data"]["object"]["metadata"]={"company_id":"999"}
        self.assertEqual(self.check()["company_id"],123)
        self.event["id"]="evt_retry"
        self.assertEqual(self.check()["payment_reference"],"stripe:in_synthetic")

    def test_wrong_amount_currency_status_identity_or_mode(self):
        for key,value in [("amount_paid",39899),("amount_paid",39900.0),("currency","usd"),
                          ("status","open"),("customer","cus_other"),("id","in_other"),
                          ("livemode",True),("amount_remaining",1),("amount_remaining",False)]:
            with self.subTest(key=key,value=value):
                before=self.invoice[key]
                self.invoice[key]=value
                self.assertEqual(self.check()["decision"],"reject")
                self.invoice[key]=before

    def test_nonpayment_events_do_not_activate(self):
        for kind in ["charge.refunded","charge.dispute.created","invoice.payment_failed",
                     "customer.subscription.deleted","invoice.voided"]:
            self.event["type"]=kind
            self.assertEqual(self.check()["decision"],"review_nonpayment")
        self.event["type"]="invoice.paid"
        self.assertEqual(self.check()["decision"],"ignore")
        self.event["type"]=[]
        self.assertEqual(self.check()["decision"],"reject")

if __name__=="__main__":
    unittest.main()
