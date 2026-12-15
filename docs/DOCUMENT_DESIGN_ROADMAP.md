# M20A — Safe company-specific document designer

## M20A.1 foundation (candidate)
- Existing classic design remains the default for all current export callers.
- Five bounded presets change only logo alignment, title accent and table presentation. The existing column widths, A4 margins, fonts, document model, totals, VAT, statutory identity and payment data are unchanged.
- Design configuration has an explicit version. Unknown or invalid configurations fall back to classic. Brand colours must satisfy the contrast bound.
- The optional design parameter is for synthetic previews/test fixtures at this stage; no live company preference is read by existing exports.
- Actual PDF fixture checks cover 50-line quote/invoice, simple tax invoice and supplier LPO for every preset. CI extracts totals, identity, TRNs and line markers, checks A4 page bounds, and rasterizes first/final pages. These checks do not prove absence of every overlap; visual acceptance is still required.

## Release gates
1. Pass Flutter and real PDF fixture checks; inspect rasterized pages and compare classic rendering with pre-designer baseline. Add long unbroken text, extreme names, multilingual glyphs, logos, section headers, long notes and page-break fixtures.
2. Persist company-scoped design settings with authenticated admin authorization and version checks. Snapshot the design at document issuance on the server; do not read mutable live preferences when re-exporting historical documents.
3. Reuse the actual PDF renderer for preview. Keep customization to validated settings and reject unrenderable designs without overwriting the last good configuration.
4. Extend to receipts, statements and corrections with separate layouts. Custom letterhead must reserve validated header/footer areas, never overlay financial or statutory content, and use private company-scoped immutable asset versions.
5. Preserve existing archive bytes; review current updated-layout quote/invoice re-export behavior separately before enabling per-company designs. Do not change e-invoice structured payloads or enable any live ASP capabilities.
6. Test Windows/web export and company switching. Release only after cross-company tests, snapshot/re-export tests and visual review.

No company setting or historical snapshot has been changed in M20A.1. No designer UI or production activation is included yet.

## Five-step implementation checkpoint
1. Initial renderer and five preset PDF checks passed in ERP validation run 49529063854.
2. Company design preferences and immutable issuance snapshots are implemented in scripts/document_design_candidate.sql. The candidate is not deployed. Signed-JWT tests cover tenant isolation, invalid palette, stale revisions, snapshot write denial, quotation/issued LPO/invoice/receipt capture and unchanged financial amounts. Separate tax-invoice issuance snapshot and user-role acceptance remain required.
3. Settings > Document designer now has per-type preset/colour selection, live approximate commercial preview and real PDF sample export. Company design saves and snapshot-driven exports are locked by ERP_DOCUMENT_DESIGNS (default false). Original quote/invoice/receipt archive bytes are preferred for documents with issued snapshots once enabled. Legacy updated-layout behavior remains unchanged.
4. Commercial preview supports a local PNG banner in a reserved 60-point header area, with dimension/size limits. It is not uploaded or persisted. Receipt and statement samples use their own real renderers, with bounded colour/table styling only. Corrections retain the existing layout. LPO style snapshots do not yet freeze every asset/project label; a full immutable letterhead asset pipeline and archive review are required. Statements are live balance reports rather than immutable issued records.
5. Extended PDF fixtures include letters, receipts, statements and page-boundary checks; final build and disposable DB tests pending. The earlier managed-wording migration was deployed separately after its candidate passed; its first post-migration replay failed at Docker startup (registry rate limit/port conflict), not at a database assertion. Hosted wording table RLS and no anon access verified. Database workflow concurrency was added to reduce competing startups.

Do not enable the custom design flag in the live ERP until all required checks and manual preview acceptance pass. Do not save custom designs with an older client that exports classic layouts; minimum client/version rollout and archive compatibility need review.

## Letterhead deployment checkpoint — 2026-12-15
- Disposable DB run 49542510568 passed, including M20A_LETTERHEAD_IMMUTABILITY_PASS and M17_RELEASE_LOCK_SECURITY_BASELINE_PASS. Application run 49541857222 passed Windows/web builds, Flutter tests and 35 PDF fixtures.
- Applied migration 20261215124546_immutable_document_letterheads; canonical migration mirrored in repository. Hosted audit confirmed private bucket, both scoped letterhead policies, no anonymous preference update, no authenticated snapshot writes, zero saved letterheads at audit time. No live financial records or design preferences changed.
- Manual acceptance build: flutter run -d windows --dart-define=ERP_DOCUMENT_DESIGNS=true. Upload a bounded PNG banner (max 2 MB, 300–3000 px wide, 3:1–12:1 ratio), save, reopen and export sample; verify new issued documents in a test workflow and verify older documents keep their design. Custom letterhead supported for commercial documents only. Do not use real financial documents solely for testing. Keep general rollout gated until manual acceptance and compatible client rollout. Post-deployment migration replay pending.
