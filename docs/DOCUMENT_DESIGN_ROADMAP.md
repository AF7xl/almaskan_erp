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
