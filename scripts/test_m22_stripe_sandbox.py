import copy
import hashlib
import hmac
import json
import sqlite3
import time
import unittest
from types import SimpleNamespace
from unittest.mock import Mock

import stripe
from m22_stripe_sandbox import (test_key as require_test_key,verify_event,
    invoice_evidence,invoice_intent_id,store_event,checkout,handle_event,refund_test)

class SandboxTests(unittest.TestCase):
    def setUp(self):
        self.invoice={"id":"in_fixture","object":"invoice","livemode":False,
            "customer":"cus_fixture","subscription":"sub_fixture","currency":"aed",
            "status":"paid","amount_paid":39900,"amount_remaining":0,"paid_out_of_band":False,
            "payment_intent":"pi_fixture","lines":{"has_more":False,"data":[{"price":{"id":"price_fixture"},
                "quantity":1,"proration":False,"amount":39900,"period":{"start":100,"end":200}}]}}
        self.event={"id":"evt_fixture","object":"event","livemode":False,
                    "type":"invoice.payment_succeeded","data":{"object":copy.deepcopy(self.invoice)}}
        self.secret="whsec_synthetic_fixture"
        self.conn=sqlite3.connect(":memory:")
        self.conn.execute("CREATE TABLE events(id TEXT PRIMARY KEY,kind TEXT,decision TEXT,invoice TEXT)")
        self.conn.execute("CREATE TABLE invoice_evidence(invoice TEXT PRIMARY KEY,period_start INTEGER,period_end INTEGER)")

    def tearDown(self):
        self.conn.close()

    def header(self,body,timestamp):
        sig=hmac.new(self.secret.encode(),str(timestamp).encode()+b"."+body,hashlib.sha256).hexdigest()
        return f"t={timestamp},v1={sig}"

    def test_current_invoice_and_payment_contract(self):
        modern=copy.deepcopy(self.invoice)
        modern.pop("subscription")
        modern.pop("payment_intent")
        modern.pop("paid_out_of_band")
        modern["parent"]={"type":"subscription_details","subscription_details":{"subscription":"sub_fixture"}}
        line=modern["lines"]["data"][0]
        line.pop("price")
        line.pop("proration")
        line.update({"invoice":"in_fixture","livemode":False,"currency":"aed",
            "pricing":{"type":"price_details","price_details":{"price":"price_fixture"}},
            "parent":{"type":"subscription_item_details","subscription_item_details":{
                "subscription":"sub_fixture","proration":False}}})
        payment={"object":"invoice_payment","livemode":False,"invoice":"in_fixture",
            "status":"paid","currency":"aed","amount_paid":39900,
            "payment":{"type":"payment_intent","payment_intent":"pi_fixture"}}
        api=SimpleNamespace(InvoicePayment=SimpleNamespace(list=Mock(
            return_value={"data":[payment],"has_more":False})))
        self.assertEqual(invoice_evidence(modern,"cus_fixture","sub_fixture","price_fixture")["invoice"],"in_fixture")
        self.assertEqual(invoice_intent_id(api,modern),"pi_fixture")
        modern["subscription"]="sub_wrong"
        with self.assertRaises(ValueError):
            invoice_evidence(modern,"cus_fixture","sub_fixture","price_fixture")
        modern.pop("subscription")
        payment["invoice"]="in_other"
        with self.assertRaises(ValueError):
            invoice_intent_id(api,modern)
        payment["invoice"]="in_fixture"
        payment["payment"]["type"]="payment_record"
        with self.assertRaises(ValueError):
            invoice_intent_id(api,modern)
        payment["payment"]["type"]="payment_intent"
        api.InvoicePayment.list.return_value["has_more"]=True
        with self.assertRaises(ValueError):
            invoice_intent_id(api,modern)

    def test_real_sdk_signature_and_mode(self):
        body=json.dumps(self.event).encode()
        now=int(time.time())
        header=self.header(body,now)
        self.assertEqual(verify_event(stripe,body,header,self.secret)["id"],"evt_fixture")
        with self.assertRaises(Exception):
            verify_event(stripe,body+b" ",header,self.secret)
        for timestamp in (now-301,now+301):
            with self.assertRaises(Exception):
                verify_event(stripe,body,self.header(body,timestamp),self.secret)
        live=copy.deepcopy(self.event)
        live["livemode"]=True
        raw=json.dumps(live).encode()
        with self.assertRaises(ValueError):
            verify_event(stripe,raw,self.header(raw,now),self.secret)
        with self.assertRaises(ValueError):
            require_test_key("sk_live_synthetic")

    def test_invoice_validation_and_deduplication(self):
        api=SimpleNamespace(Invoice=SimpleNamespace(retrieve=Mock(return_value=self.invoice)))
        invoke=lambda:handle_event(api,self.conn,self.event,"cus_fixture","sub_fixture","price_fixture")
        self.assertEqual(invoke(),"review_payment")
        self.assertEqual(invoke(),"duplicate_event")
        self.event["id"]="evt_second"
        self.assertEqual(invoke(),"review_payment")
        self.assertEqual(self.conn.execute("SELECT count(*) FROM invoice_evidence").fetchone()[0],1)
        self.invoice["amount_paid"]=1
        with self.assertRaises(ValueError):
            invoke()
        self.event["type"]="invoice.payment_failed"
        self.event["id"]="evt_failed"
        self.assertEqual(invoke(),"review_exception")
        self.assertEqual(self.conn.execute("SELECT count(*) FROM invoice_evidence").fetchone()[0],1)

    def test_checkout_test_mode_fixed_price(self):
        price={"id":"price_fixture","active":True,"livemode":False,"currency":"aed",
               "unit_amount":39900,"type":"recurring","billing_scheme":"per_unit",
               "recurring":{"interval":"month","interval_count":1,"usage_type":"licensed"}}
        session=SimpleNamespace(list=Mock(return_value={"data":[],"has_more":False}),
            create=Mock(return_value={"id":"cs_test_fixture","livemode":False,"url":"https://checkout.stripe.com/c/pay/synthetic"}))
        api=SimpleNamespace(Customer=SimpleNamespace(retrieve=Mock(return_value={"id":"cus_fixture","livemode":False})),
            Price=SimpleNamespace(retrieve=Mock(return_value=price)),
            checkout=SimpleNamespace(Session=session),
            Subscription=SimpleNamespace(list=Mock(return_value={"data":[],"has_more":False})))
        self.assertTrue(checkout(api,"cus_fixture","price_fixture","request").startswith("https://checkout.stripe.com/"))
        self.assertEqual(session.create.call_args.kwargs["line_items"],[{"price":"price_fixture","quantity":1}])
        self.assertEqual(session.create.call_args.kwargs["mode"],"subscription")
        api.Subscription.list.return_value={"data":[{"status":"active"}],"has_more":False}
        with self.assertRaises(ValueError):
            checkout(api,"cus_fixture","price_fixture","different")
        self.assertEqual(session.create.call_count,1)

    def test_refund_test_rejects_wrong_charge(self):
        intent={"id":"pi_fixture","livemode":False,"customer":"cus_fixture","status":"succeeded",
            "currency":"aed","amount_received":39900,"latest_charge":"ch_fixture"}
        charge={"id":"ch_fixture","livemode":False,"customer":"cus_fixture","payment_intent":"pi_fixture",
            "paid":True,"captured":True,"currency":"aed","amount_captured":39900,"amount_refunded":0}
        refund=Mock(return_value={"id":"re_fixture","amount":39900,"currency":"aed","payment_intent":"pi_fixture","status":"succeeded"})
        api=SimpleNamespace(PaymentIntent=SimpleNamespace(retrieve=Mock(return_value=intent)),
            Charge=SimpleNamespace(retrieve=Mock(return_value=charge)),Refund=SimpleNamespace(create=refund))
        self.assertEqual(refund_test(api,self.invoice,"cus_fixture","sub_fixture","price_fixture","request")["refund"],"re_fixture")
        charge["amount_refunded"]=39900
        with self.assertRaises(ValueError):
            refund_test(api,self.invoice,"cus_fixture","sub_fixture","price_fixture","request")
        self.assertEqual(refund.call_count,1)

if __name__=="__main__":
    unittest.main()
