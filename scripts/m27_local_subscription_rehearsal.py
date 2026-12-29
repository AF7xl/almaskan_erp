"""Convert the approved synthetic browser applicant to a paid fixture locally.

No Stripe call, charge, provider activation, or hosted database operation.
This is a UI rehearsal of the paid entitlement after the separate signed
Stripe fixture and real sandbox checks. Never use for actual payments.
"""
import argparse
import json
import re
import subprocess
import sys
from m22_stripe_to_erp_local import local_stack


APPLICANT = re.compile(r"erp-applicant-[0-9a-f]{12}@example\.com\Z")


def arguments(config, email):
    if not isinstance(email, str) or not APPLICANT.fullmatch(email):
        raise ValueError("Only the generated synthetic pending applicant is eligible")
    return local_stack(config) + ["-v", "applicant=" + email]


SQL = """begin;
-- Exact already-reviewed local applicant; no new user or company created.
select r.company_id as company,replace(r.request_id::text,'-','') as tag,
       (statement_timestamp() at time zone 'Asia/Dubai')::date as day
 from erp_private.registration_requests r join auth.users a on a.id=r.applicant
 where a.email=:'applicant' and r.state='approved' and r.reviewed_by is not null
   and a.email_confirmed_at is not null and r.company_id>2
 \\gset
-- Never overwrite an existing binding, including a real Stripe sandbox binding.
insert into erp_private.stripe_test_bindings(company_id,customer_id,subscription_id,price_id)
 values(:'company'::integer,'cus_rehearsal'||:'tag','sub_rehearsal'||:'tag','price_rehearsal'||:'tag')
 on conflict(company_id) do nothing;
select coalesce((select starts_on from erp_private.stripe_test_invoices
 where invoice_id='in_rehearsal'||:'tag'),:'day'::date) as starts \\gset
select erp_private.apply_stripe_test_invoice('evt_rehearsal'||:'tag','in_rehearsal'||:'tag',
 'cus_rehearsal'||:'tag','sub_rehearsal'||:'tag','price_rehearsal'||:'tag','ch_rehearsal'||:'tag',
 39900,'aed',:'starts'::date,(:'starts'::date+interval '1 month')::date,false);
commit;
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--applicant", required=True, help="Local synthetic applicant email from admin terminal")
    parser.add_argument("--confirm-synthetic-payment", action="store_true")
    args = parser.parse_args()
    if not args.confirm_synthetic_payment:
        raise SystemExit("Explicit --confirm-synthetic-payment required; no real payment is verified.")
    try:
        command = arguments(json.load(sys.stdin), args.applicant)
        result = subprocess.run(command, input=SQL, text=True, capture_output=True, timeout=30)
        if result.returncode or result.stdout.strip() not in ("posted", "duplicate"):
            raise ValueError("Local applicant or subscription fixture requires review")
    except (ValueError, KeyError, TypeError, OSError, subprocess.SubprocessError):
        raise SystemExit("LOCAL_PAID_REHEARSAL_BLOCKED: verify applicant, local schema and existing binding.")
    print("LOCAL_PAID_REHEARSAL_" + result.stdout.strip().upper() + ": synthetic AED 399; no charge or hosted access.")


if __name__ == "__main__":
    main()
