import json
import hashlib
import hmac
import time
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

import m28_stripe_event_worker as w


class WorkerTest(unittest.TestCase):
    def setUp(self):
        self.temp = TemporaryDirectory()
        self.path = Path(self.temp.name) / "receipts.db"
        self.conn = w.open_queue(self.path)
        self.events = {}
        self.resources = {}
        self.bindings = {
            "cus_A": {"customer":"cus_A","subscription":"sub_A","price":"price_A","company":3},
            "cus_B": {"customer":"cus_B","subscription":"sub_B","price":"price_A","company":4},
        }
        self.api = SimpleNamespace(
            Invoice=SimpleNamespace(retrieve=self.resources.__getitem__),
            Charge=SimpleNamespace(retrieve=self.resources.__getitem__),
            Subscription=SimpleNamespace(retrieve=self.resources.__getitem__),
            checkout=SimpleNamespace(Session=SimpleNamespace(retrieve=self.resources.__getitem__)))
        self.post = Mock(return_value="posted")
        self.verify = patch.object(w,"verify_event",side_effect=lambda sdk,body,sig,secret:json.loads(body))
        self.verify.start()
        self.canonical = patch.object(w,"canonical_payment",side_effect=lambda api,i,c,s,p:
            {"invoice":i,"customer":c,"subscription":s,"price":p})
        self.evidence = self.canonical.start()

    def tearDown(self):
        self.conn.close()
        self.verify.stop()
        self.canonical.stop()
        self.temp.cleanup()

    def event(self, eid="evt_A", kind="invoice.paid", oid="in_A", customer="cus_A", **extra):
        event = {"id":eid,"object":"event","livemode":False,"type":kind,
                 "data":{"object":{"id":oid,"customer":customer,**extra}}}
        self.events[eid] = event
        self.resources[oid] = {"id":oid,"customer":customer,"livemode":False,**extra}
        return event

    def enqueue(self, event):
        return w.accept(self.conn,None,json.dumps(event).encode(),"signature","secret")

    def drain(self, now=1000):
        return w.process(self.conn,self.api,self.events.__getitem__,self.bindings.get,self.post,now=now)

    def state(self,eid):
        return self.conn.execute("SELECT state,company FROM receipts WHERE id=?",(eid,)).fetchone()

    def test_durable_replay_and_two_company_routing(self):
        a = self.event()
        b = self.event("evt_B",oid="in_B",customer="cus_B")
        self.assertEqual(self.enqueue(a),"queued")
        self.assertEqual(self.enqueue(a),"duplicate")
        self.enqueue(b)
        self.conn.close()
        self.conn = w.open_queue(self.path)
        self.assertEqual(self.drain()["posted"],2)
        self.assertEqual(self.state("evt_A"),("posted",3))
        self.assertEqual(self.state("evt_B"),("posted",4))
        self.assertEqual(self.drain()["posted"],0)
        self.assertEqual(self.post.call_count,2)
        self.assertEqual(self.post.call_args_list[1].args[1]["customer"],"cus_B")

    def test_both_invoice_events_use_same_immutable_invoice(self):
        self.enqueue(self.event())
        self.enqueue(self.event("evt_A2",kind="invoice.payment_succeeded"))
        self.post.side_effect=["posted","duplicate"]
        result=self.drain()
        self.assertEqual((result["posted"],result["duplicate"]),(1,1))
        self.assertEqual(self.post.call_args_list[0].args[1],self.post.call_args_list[1].args[1])

    def test_conflicting_replay_and_bad_signature(self):
        self.enqueue(self.event())
        with self.assertRaises(ValueError):
            self.enqueue(self.event(oid="in_other"))
        with patch.object(w,"verify_event",side_effect=RuntimeError("bad sig")):
            with self.assertRaises(ValueError):
                self.enqueue(self.event("evt_B"))
        self.assertIsNone(self.state("evt_B"))

    def test_reject_live_and_other_account(self):
        e=self.event()
        e["livemode"]=True
        with self.assertRaises(ValueError):
            self.enqueue(e)
        e["livemode"]=False
        e["account"]="acct_other"
        with self.assertRaises(ValueError):
            self.enqueue(e)
        self.assertEqual(self.post.call_count,0)

    def test_checkout_never_grants_access(self):
        self.enqueue(self.event(kind="checkout.session.completed",oid="cs_test_A"))
        self.assertEqual(self.drain()["observed"],1)
        self.post.assert_not_called()

    def test_risk_blocks_same_company_not_other_and_resolution(self):
        self.enqueue(self.event())
        self.enqueue(self.event("evt_B",oid="in_B",customer="cus_B"))
        self.enqueue(self.event("evt_R",kind="charge.refunded",oid="ch_A"))
        result=self.drain()
        self.assertEqual((result["review"],result["retry"],result["posted"]),(1,1,1))
        self.assertEqual(self.state("evt_R"),("review",3))
        self.assertEqual(self.state("evt_A"),("retry",3))
        self.assertEqual(self.state("evt_B"),("posted",4))
        w.resolve_review(self.conn,"evt_R","provider_verified")
        self.assertEqual(self.drain(now=2000)["posted"],1)
        with self.assertRaises(ValueError):
            w.resolve_review(self.conn,"evt_R","provider_verified")

    def test_unidentified_risk_blocks_all(self):
        self.enqueue(self.event())
        self.enqueue(self.event("evt_R",kind="charge.dispute.created",oid="dp_A",charge="ch_unknown"))
        self.drain()
        self.assertEqual(self.state("evt_R")[0],"review")
        self.assertEqual(self.state("evt_A")[0],"retry")
        self.post.assert_not_called()

    def test_canonical_event_identity_and_customer_mismatch(self):
        e=self.event()
        self.enqueue(e)
        self.resources["in_A"]["customer"]="cus_B"
        self.drain()
        self.assertEqual(self.state("evt_A")[0],"review")
        self.post.assert_not_called()
        self.enqueue(self.event("evt_B",oid="in_B"))
        self.events["evt_B"]["data"]["object"]["id"]="in_C"
        self.drain()
        self.assertEqual(self.state("evt_B")[0],"review")

    def test_retry_after_transient_failure(self):
        self.enqueue(self.event())
        self.post.side_effect=[RuntimeError("lost response"),"duplicate"]
        self.assertEqual(self.drain()["retry"],1)
        self.assertEqual(self.drain()["duplicate"],0)
        self.assertEqual(self.drain(now=2000)["duplicate"],1)

    def test_normal_subscription_update_does_not_block_payment(self):
        self.enqueue(self.event())
        self.enqueue(self.event("evt_S",kind="customer.subscription.updated",oid="sub_A",
            status="active",cancel_at_period_end=False,
            items={"has_more":False,"data":[{"price":{"id":"price_A"},"quantity":1}]}))
        result=self.drain()
        self.assertEqual((result["observed"],result["posted"]),(1,1))

    def test_real_sdk_signed_receipt(self):
        try:
            import stripe
        except ImportError:
            self.skipTest("Pinned Stripe SDK is installed in CI")
        event = self.event()
        event["data"]["object"]["object"]="invoice"
        body=json.dumps(event).encode()
        secret="whsec_synthetic_fixture"
        timestamp=str(int(time.time()))
        digest=hmac.new(secret.encode(),timestamp.encode()+b"."+body,hashlib.sha256).hexdigest()
        header=f"t={timestamp},v1={digest}"
        from m22_stripe_sandbox import verify_event
        with patch.object(w,"verify_event",verify_event):
            self.assertEqual(w.accept(self.conn,stripe,body,header,secret),"queued")
            with self.assertRaises(ValueError):
                w.accept(self.conn,stripe,body+b" ",header,secret)
            self.assertEqual(w.accept(self.conn,stripe,body,header,secret),"duplicate")

    def test_unknown_customer_not_posted(self):
        self.enqueue(self.event(customer="cus_unbound"))
        self.assertEqual(self.drain()["review"],1)
        self.post.assert_not_called()


if __name__=="__main__":
    unittest.main()
