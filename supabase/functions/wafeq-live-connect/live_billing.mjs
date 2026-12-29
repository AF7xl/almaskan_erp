// Billing eligibility is necessary but never sufficient for live release.
export function paidComplete(status, company) {
  return Number.isSafeInteger(company) && company>0 && !!status &&
    status.company_id===company && status.state==="active" &&
    status.plan_code==="complete" && status.amount_fils===44900 &&
    status.currency==="AED" && status.live_billing_eligible===true;
}
