import sqlite3
import unittest
from unittest.mock import Mock, patch
import m32_stripe_checkout_local as helper
from m32_stripe_checkout_local import checked_session, checkout_identity, PRICE

REQUEST="fc05572b-c45e-466f-8a9d-ff8a1847bec7"
CUSTOMER="cus_Synthetic1"
GOOD={"id":"cs_test_Synthetic1","livemode":False,"customer":CUSTOMER,
      "client_reference_id":REQUEST,"mode":"subscription","status":"complete",
      "payment_status":"paid","currency":"aed","amount_total":39900,
      "subscription":"sub_Synthetic1"}

class CheckoutContract(unittest.TestCase):
    def test_paid_sandbox(self):
        self.assertEqual(checked_session(GOOD,CUSTOMER,REQUEST),
                         ("cs_test_Synthetic1","sub_Synthetic1"))

    def test_unpaid_live_bad_customer_wrong_amount_or_request(self):
        for changes in ({"livemode":True},{"customer":"cus_Other"},{"client_reference_id":"other"},
                        {"amount_total":40000},{"payment_status":"unpaid"},{"status":"open"},
                        {"currency":"usd"},{"mode":"payment"},{"id":"cs_live_other"}):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                checked_session({**GOOD,**changes},CUSTOMER,REQUEST)

    def test_complete_requires_exact_amount(self):
        with self.assertRaises(ValueError):
            checked_session(GOOD,CUSTOMER,REQUEST,44900)
        self.assertEqual(checked_session({**GOOD,"amount_total":44900},CUSTOMER,REQUEST,44900),
            ("cs_test_Synthetic1","sub_Synthetic1"))

    def test_checkout_return_not_payment(self):
        opened={**GOOD,"status":"open","payment_status":"unpaid"}
        self.assertEqual(checkout_identity(opened,CUSTOMER,REQUEST),GOOD["id"])
        with self.assertRaises(ValueError):
            checked_session(opened,CUSTOMER,REQUEST)

class CanonicalCompleteContract(unittest.TestCase):
    def test_exact_amount_through_invoice_intent_and_charge(self):
        from m22_stripe_to_erp_local import canonical_payment
        from datetime import datetime,timezone
        api=Mock()
        cid,sub,pid,iid="cus_complete","sub_complete","price_complete","in_complete"
        api.Customer.retrieve.return_value={"id":cid,"livemode":False}
        api.Price.retrieve.return_value={"id":pid,"livemode":False,"active":True,"currency":"aed",
          "unit_amount":44900,"type":"recurring","billing_scheme":"per_unit",
          "recurring":{"interval":"month","interval_count":1,"usage_type":"licensed"}}
        api.Subscription.retrieve.return_value={"id":sub,"livemode":False,"customer":cid,
          "items":{"has_more":False,"data":[{"price":{"id":pid},"quantity":1}]}}
        invoice={"id":iid,"object":"invoice","livemode":False,"customer":cid,"subscription":sub,
          "status":"paid","currency":"aed","amount_paid":44900,"amount_remaining":0,"paid_out_of_band":False,
          "collection_method":"charge_automatically","billing_reason":"subscription_cycle","payment_intent":"pi_complete",
          "lines":{"has_more":False,"data":[{"price":{"id":pid},"quantity":1,"proration":False,"amount":44900,
          "period":{"start":int(datetime(2026,12,1,tzinfo=timezone.utc).timestamp()),"end":int(datetime(2027,1,1,tzinfo=timezone.utc).timestamp())}}]}}
        intent={"id":"pi_complete","livemode":False,"customer":cid,"currency":"aed","status":"succeeded","amount_received":44900,"latest_charge":"ch_complete"}
        charge={"id":"ch_complete","livemode":False,"customer":cid,"payment_intent":"pi_complete","paid":True,"captured":True,
          "disputed":False,"refunded":False,"currency":"aed","amount_captured":44900,"amount_refunded":0}
        api.Invoice.retrieve.return_value=invoice
        api.PaymentIntent.retrieve.return_value=intent
        api.Charge.retrieve.return_value=charge
        self.assertEqual(canonical_payment(api,iid,cid,sub,pid,44900)["amount_fils"],44900)
        with self.assertRaises(ValueError):
            canonical_payment(api,iid,cid,sub,pid)
        for obj,key in ((invoice,"amount_paid"),(intent,"amount_received"),(charge,"amount_captured")):
            obj[key]=39900
            with self.assertRaises(ValueError):
                canonical_payment(api,iid,cid,sub,pid,44900)
            obj[key]=44900
        charge["amount_refunded"]=1
        with self.assertRaises(ValueError):
            canonical_payment(api,iid,cid,sub,pid,44900)

class RehearsalContract(unittest.TestCase):
    def setUp(self):
        self.conn=sqlite3.connect(":memory:")
        self.addCleanup(self.conn.close)
        helper.init_attempts(self.conn)
        self.row={"company":3,"request":REQUEST,"owner":"e3ea38ba-aba7-47b1-b438-bc3aca216f9d"}
        self.api=Mock()
        self.api.Price.retrieve.return_value={"id":PRICE,"livemode":False,"active":True,
            "currency":"aed","unit_amount":39900,"type":"recurring","billing_scheme":"per_unit",
            "tax_behavior":"inclusive","recurring":{"interval":"month","interval_count":1,"usage_type":"licensed"}}
        self.api.Customer.create.return_value=self.api.Customer.retrieve.return_value={"id":CUSTOMER,"livemode":False}
        self.api.Subscription.list.return_value={"has_more":False,"data":[]}
        self.session={**GOOD,"status":"open","payment_status":"unpaid","url":"https://checkout.stripe.com/c/pay/synthetic"}
        self.api.checkout.Session.create.return_value=self.api.checkout.Session.retrieve.return_value=self.session

    @patch.object(helper,"query",return_value="trial")
    @patch.object(helper,"existing_binding",return_value=None)
    def test_retry_reuses_same_customer_and_checkout(self,binding,query):
        first=helper.prepare({},self.conn,self.api,self.row)
        self.assertEqual(helper.prepare({},self.conn,self.api,self.row),first)
        self.api.Customer.create.assert_called_once()
        self.api.checkout.Session.create.assert_called_once()
        self.assertEqual(self.conn.execute("SELECT company,owner,customer,checkout FROM m32_attempts").fetchone(),
            (3,self.row["owner"],CUSTOMER,GOOD["id"]))

    @patch.object(helper,"query",return_value="trial")
    @patch.object(helper,"existing_binding",return_value=None)
    def test_complete_checkout_pins_plan(self,binding,query):
        price="price_CompleteFixture"
        self.api.Price.retrieve.return_value.update(id=price,unit_amount=44900)
        self.assertEqual(helper.prepare({},self.conn,self.api,self.row,"complete",price),self.session["url"])
        self.assertEqual(self.api.checkout.Session.create.call_args.kwargs["line_items"],[{"price":price,"quantity":1}])
        self.api.Price.retrieve.return_value.update(id=PRICE,unit_amount=39900)
        with self.assertRaises(ValueError):
            helper.prepare({},self.conn,self.api,self.row)
        self.api.checkout.Session.create.assert_called_once()

    @patch.object(helper,"query")
    @patch.object(helper,"existing_binding")
    @patch.object(helper,"canonical_payment")
    @patch.object(helper,"bound_subscription",return_value={"latest_invoice":"in_Synthetic1"})
    def test_binding_uses_verified_owner_without_posting(self,subscription,canonical,binding,query):
        self.conn.execute("INSERT INTO m32_attempts VALUES(?,?,?,?,?,?)",
            (REQUEST,3,self.row["owner"],1,CUSTOMER,GOOD["id"]))
        self.api.checkout.Session.retrieve.return_value=GOOD
        self.api.Invoice.retrieve.return_value={"billing_reason":"subscription_create"}
        binding.return_value={"customer":CUSTOMER,"subscription":GOOD["subscription"],"price":PRICE}
        self.assertEqual(helper.bind({},self.conn,self.api,self.row),"in_Synthetic1")
        canonical.assert_called_once_with(self.api,"in_Synthetic1",CUSTOMER,GOOD["subscription"],PRICE)
        sql=query.call_args.args[1]
        self.assertIn("insert into erp_private.stripe_test_bindings",sql)
        self.assertNotIn("apply_stripe_test_invoice",sql)
        self.assertEqual(query.call_args.kwargs["owner"],self.row["owner"])
        self.assertEqual(query.call_args.kwargs["company"],3)
        with self.assertRaises(ValueError):
            helper.bind({},self.conn,self.api,{**self.row,"company":4})
        self.assertEqual(query.call_count,1)


if __name__=="__main__":
    unittest.main()
