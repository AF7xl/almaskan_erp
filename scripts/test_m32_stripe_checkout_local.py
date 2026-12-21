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

    def test_checkout_return_not_payment(self):
        opened={**GOOD,"status":"open","payment_status":"unpaid"}
        self.assertEqual(checkout_identity(opened,CUSTOMER,REQUEST),GOOD["id"])
        with self.assertRaises(ValueError):
            checked_session(opened,CUSTOMER,REQUEST)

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
