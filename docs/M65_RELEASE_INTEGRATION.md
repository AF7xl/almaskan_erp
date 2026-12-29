# M65 release integration candidate — 29 December 2026

Launch target: 5 January 2027 (UAE); freeze and go/no-go on 4 January.
Tracker: https://github.com/AF7xl/almaskan_erp/issues/25.

## Candidate lineage

Starting revision 37727e371620752bafc77722ceb03af52449ce16 includes the stacked M32–M64 product development
and verified maintenance evidence. Compared with main b308571e1c1e5c54db86da746b785386ff4786aa,
it was 258 commits ahead and zero behind. Separate PR #5 (BOQ) was not
an ancestor: bring its three product/test patches across after clean context
application, preserving the current branch's other changes. Add its explicit
Chrome test to ERP validation. In PR #5's historical run 50122703843, the
BOQ Chrome test and Windows build passed; the separate browser image upload
test failed. Do not treat that old run as current acceptance.

The candidate contains the welcome tour, e-invoice mode separation,
commercial and admin workspace development, customer journeys, multi-company
entitlements, quality engine and controlled maintenance work. The isolated
Seer exercise PR #8 is intentionally not a product change. Stack source
branch ancestry is retained; no independent merge of historical PRs or
default-branch promotion is authorized by this document.

## M65 BOQ change

Trim and uppercase units for preview, RPC save and quotation conversion;
validate descriptions, quantity, markup, cost inputs and line sections;
display useful row errors and valid individual line totals; preserve the
server response ID/total reconciliation and existing idempotency boundary.
The editor's injected save/template callbacks permit synthetic widget
regression tests without a live database.

## Exact branch CI

Pushes to qa/m65-release-integration run ERP validation (including full
Flutter tests, Chrome BOQ and image checks, PDF fixtures, synthetic web/
operator builds, Windows build, maintenance contracts), disposable ERP DB
validation, M52 integrated registration and ledger acceptance (including
review-only private package builds), and M62–M64 isolated maintenance
rehearsal. No credentialed hosted deployment, hosted DB migration, Stripe
charge, live ASP submission or production release is added by these changes.
Existing trusted-base automation, approval gates and main-only privileged
listeners are unchanged. Wait for all applicable jobs on the exact candidate,
investigate any failed job, and repeat affected checks after a fix.

The hosted Cloudflare synthetic provider rehearsal passed at M64; do not
repeat it just for the BOQ change. Temporary verification credential cleanup
still requires owner confirmation. Hosted private customer/admin acceptance,
backup and reviewed migration/application package deployment, commercial
readiness, distinct clean production configuration and explicit founder
approval remain separate launch gates. No arbitrary unattended repair claim.
