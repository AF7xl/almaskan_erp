# SME contractor ERP — agreed expansion scope

Date: 2026-12-15. Scope decision: retain a straightforward small/medium contractor ERP; add project estimation/BOQ and basic LPO management before commercial SaaS release. Do not implement the broader procurement/site/HR roadmap at this stage. Existing M17 production e-invoice locks and acceptance obligations remain unchanged.

## Workflow

Enquiry/project → optional internal estimate & BOQ → quotation → customer approval → optional received LPO → execution and recorded expenses → existing invoice/payment workflow → project close.

Customers can still create quotations without an estimate, and work under an approved quotation/contract without an LPO, subject to the company's eventual settings. Do not convert an LPO into a tax invoice or automatically post revenue, cost, cash or VAT from an order.

## Project estimation & BOQ

- Add a project detail tab, Estimation & BOQ. One estimate belongs to one authorized company and project. Draft, saved revision and linked quotation history; internal costs are confidential and never exported on customer-facing quotations.
- BOQ item: section/header, description, quantity (three decimal places), unit (reuse existing validated quotation units), estimated material, labour, transportation and subcontractor costs per unit, optional other cost per unit. A lump-sum line can represent shared overhead, transport or subcontract scope; do not count it twice.
- Use integer AED fils; no binary floating-point for monetary calculations. Cost category totals, total estimated cost, profit markup on cost (explicitly distinguish markup from margin), proposed selling unit rates, proposed quoted amount, estimated gross profit and actual expected margin. Round selling unit rates and row totals exactly as the existing quotation engine; display the resulting estimated profit, not an unrounded target. VAT on quotation remains separate. Cost inputs exclude recoverable VAT, include non-recoverable VAT when applicable.
- Convert a selected saved estimate revision into an editable quotation draft using only customer-facing descriptions, headers, quantities, units and proposed rates. Existing quote server recalculation and numbering/approval remain authoritative; no automatic issuance. Preserve estimate/revision linkage and conversion idempotency; warn if quotation changes relative to the estimate. Avoid exposing internal costs in PDF, exports, or customer portal.
- Initial comparison is estimated versus recorded project cost, with clear coverage labels. Existing material allocation ledger remains the actual cost source; labour/subcontract/transport are estimates only unless independently recorded and classified. Never infer unrecorded actual costs or statutory profit.

## Basic LPO management

- One project tab, LPOs, with Received / Issued subregisters. Received: external customer LPO reference, received date, linked approved quotation/revision or variation, authorized amount excluding VAT, VAT/total as applicable, notes, optional file using private project-file storage, status and revision history. Multiple independently authorized orders possible; revised/superseding references do not double-count. Keep existing optional legacy project LPO text as historical information until deliberately reconciled; do not invent approved orders from it.
- Full approval is the initial supported financial linkage. Partial order amounts may be recorded as information and flagged for review; do not automatically increase/decrease current invoice caps or imply a partial billing authorization until row-level approval and invoice cap reconciliation are verified. Existing approved quotation and invoice ledger remain authoritative. Non-LPO customers retain existing workflow.
- Issued: simple supplier name/contact (reuse expense supplier data as appropriate), project, order number, date, description/quantity/unit/rate, tax treatment and total, optional delivery date, status, PDF. Draft → confirmed/issued → closed or cancelled with audit history. No mandatory supplier directory, requisition, approval hierarchy, inventory or GRN system. Supplier order is a commitment, not an expense, tax invoice or payment. Link actual expense when verified; never count both matched commitment and actual cost. For initial release do not merge order amounts into existing profit reports until matching and reconciliation are tested.
- No external document is issued automatically. Protect immutable issued records, prevent duplicates within tenant/reference context, preserve history, enforce company/project/customer linkage at database level, and restrict files to authorized users.

## Order of implementation

1. ERP-wide company isolation/security foundation (M18); verify real signed-JWT cross-company access, session/role enforcement and safe schema migrations. No premature subscription access or live ASP release.
2. Estimation & BOQ (M19): validated deterministic calculation core, persisted company/project revision model, responsive project tab, quote conversion, negative tests, estimate-vs-actual comparison.
3. Basic LPOs (M20): received register, simple issued order/PDF, private attachments, revisions, safe existing quotation linkage, expense matching and tests.
4. SaaS onboarding/subscriptions and controlled pilot; separate remaining M17 production acceptance. Validate scope and pricing with actual contractors before expansion.

Deferred: advanced procurement/GRN/inventory, resource planning, site attendance and payroll, comprehensive scheduling, subcontractor portal, AI, advanced forecasting, retention automation and other enterprise modules. Only reconsider when customer demand establishes the need.

## Release evidence

No module is complete until database isolation, immutable history, calculation parity, concurrency/idempotency, unauthorized access, financial reconciliation, Windows/web build and manual workflow checks pass. This document records scope, not completed feature implementation.
