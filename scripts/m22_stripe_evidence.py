"""Offline Stripe evidence contract. No HTTP endpoint or ledger writes.

Only pass events verified with Stripe's official SDK against the original raw
body, endpoint secret and bounded timestamp. Independently retrieve the
invoice/payment in the configured Stripe account before invoking this helper.
No customer-supplied company IDs or metadata determine the tenant.
"""
import re

def assess(event, invoice, binding, *, live=False):
    """Return a minimal reconciliation decision; never authorize fulfillment."""
    if not isinstance(event,dict) or not isinstance(invoice,dict) or not isinstance(binding,dict):
        return {"decision":"reject"}
    if type(live) is not bool or event.get("livemode") is not live or invoice.get("livemode") is not live:
        return {"decision":"reject"}
    if event.get("object")!="event" or not re.fullmatch(r"evt_[A-Za-z0-9]{1,120}",str(event.get("id",""))):
        return {"decision":"reject"}
    kind=event.get("type")
    if not isinstance(kind,str):
        return {"decision":"reject"}
    if kind in {"charge.refunded","charge.dispute.created","invoice.voided","invoice.payment_failed","customer.subscription.deleted"}:
        return {"decision":"review_nonpayment","event_id":event["id"]}
    if kind!="invoice.payment_succeeded":
        return {"decision":"ignore"}
    payload=event.get("data")
    snapshot=payload.get("object") if isinstance(payload,dict) else None
    if not isinstance(snapshot,dict) or snapshot.get("object")!="invoice" or invoice.get("object")!="invoice":
        return {"decision":"reject"}
    iid=invoice.get("id")
    if not isinstance(iid,str) or not re.fullmatch(r"in_[A-Za-z0-9]{1,120}",iid) or snapshot.get("id")!=iid:
        return {"decision":"reject"}
    customer=binding.get("customer")
    if not isinstance(customer,str) or not re.fullmatch(r"cus_[A-Za-z0-9]{1,120}",customer) or invoice.get("customer")!=customer or snapshot.get("customer")!=customer:
        return {"decision":"reject"}
    company=binding.get("company_id")
    if type(company) is not int or company<=0 or invoice.get("status")!="paid" or invoice.get("currency")!="aed" or type(invoice.get("amount_paid")) is not int or invoice["amount_paid"]!=39900 or type(invoice.get("amount_remaining")) is not int or invoice["amount_remaining"]!=0:
        return {"decision":"reject"}
    # The canonical invoice ID is a second dedupe key distinct from event ID.
    # Period/price verification, tax, settlement, refunds and disputes are
    # intentionally manual review gates, not inferred from snapshot metadata.
    return {"decision":"review_payment","event_id":event["id"],"payment_reference":"stripe:"+iid,"company_id":company,"amount_fils":39900}
