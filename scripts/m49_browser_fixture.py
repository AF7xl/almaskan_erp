"""Prepare a confirmed synthetic applicant; approve only a UI-submitted request.
Run only in disposable CI. No hosted API credentials accepted.
"""
import json
import os
from pathlib import Path
import sys
import time
import uuid
from m48_qa_campaign import API, mfa, sql

def main():
    api=API(json.load(sys.stdin))
    op=api.owner(490)
    sql("insert into erp_private.saas_operators(user_id) values('"+str(uuid.UUID(op[0]))+"');"
        "update erp_private.registration_gate set enabled=true;"
        "update erp_private.launch_pilot_gate set enabled=true;")
    strong=mfa(api,api.login(op))
    applicant=api.owner(491)
    path=Path(sys.argv[1])
    payload={"ERP_ENV":"local","ERP_BACKEND_URL":api.url,
             "ERP_BACKEND_PUBLIC_KEY":api.anon,"ERP_COMMERCIAL_REGISTRATION":"true",
             "QA_EMAIL":applicant[1],"QA_PASSWORD":applicant[2]}
    fd=os.open(path,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
    with os.fdopen(fd,"w") as f: json.dump(payload,f)
    print("M49_CONFIRMED_APPLICANT_READY",flush=True)
    deadline=time.monotonic()+1500
    while time.monotonic()<deadline:
        rows=api.rpc("erp_registration_queue",strong)
        match=next((r for r in rows if r["legal_name"]=="QA Browser Company" and r["email"]==applicant[1]),None)
        if match:
            # Give the UI time to render the pending state.
            time.sleep(5)
            approval=api.rpc("erp_review_registration",strong,{"p_request":match["request_id"],
                "p_decision":"approved","p_reference":"Disposable browser acceptance"})
            assert approval["state"]=="approved"
            token=api.login(applicant)
            assert api.rpc("erp_my_subscription",token)["state"]=="complimentary"
            rows=api.call("/rest/v1/erp_company?id=eq."+str(approval["company_id"]),token,
                          {"address":"Synthetic UAE business address","trn":"123456789012345"},method="PATCH")
            assert len(rows)==1
            print("M49_UI_REQUEST_APPROVED_AND_TRIAL_ACCESS_CONFIRMED",flush=True)
            return 0
        time.sleep(1)
    print("M49_UI_REGISTRATION_REQUEST_NOT_OBSERVED",flush=True)
    return 1

if __name__=="__main__":
    raise SystemExit(main())
