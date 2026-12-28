"""Fail closed on partial or inconsistent synthetic campaign evidence."""
import argparse
import json
from pathlib import Path

def verify(report, users, customers, projects, seed):
    requested=report.get("requested",{})
    for field,value in (("users",users),("customers_per_user",customers),
                        ("projects_per_customer",projects),("seed",seed)):
        if requested.get(field)!=value:
            raise ValueError("Unexpected campaign configuration")
    rows=report.get("tenants",[])
    if (report.get("status")!="pass" or report.get("provisioned")!=users
            or report.get("parallel_read_checks")!=users or len(rows)!=users
            or {row.get("tenant") for row in rows}!=set(range(1,users+1))):
        raise ValueError("Missing company evidence")
    n=customers*projects
    minimum={"customers":customers,"projects":n,"estimates":n,"quotes":n,
             "purchase_orders":n,"tax_invoices":n,"receipts":n,"expenses":n,
             "statements":customers,"financial_reports":1,"isolation_checks":6*n,
             "isolation_write_checks":2*n,"einvoice_register_checks":4}
    for row in rows:
        if row.get("status")!="pass" or any(row.get("counts",{}).get(k)!=v for k,v in minimum.items()):
            raise ValueError("Incomplete company workflow evidence")
    for key,value in minimum.items():
        if report.get("totals",{}).get(key)!=value*users:
            raise ValueError("Aggregate evidence does not reconcile")
    return True

if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("report",type=Path)
    for arg in ("users","customers","projects","seed"):
        p.add_argument("--"+arg,type=int,required=True)
    a=p.parse_args()
    try:
        verify(json.loads(a.report.read_text()),a.users,a.customers,a.projects,a.seed)
    except (ValueError,TypeError,KeyError,AttributeError,OSError):
        raise SystemExit("Synthetic campaign incomplete or invalid")
    print("Synthetic campaign evidence reconciled")
