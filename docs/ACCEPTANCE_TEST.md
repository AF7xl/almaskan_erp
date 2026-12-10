# Isolated ERP acceptance testing

The cloud ERP is not a throwaway test database. Do not reset, seed, or import test transactions into it. The local test mode uses only loopback port 54321 and adds a visible test banner.

## Windows prerequisites
Docker Desktop running, Node.js 20+, Python 3, Flutter 3.29.3 or compatible version.
From the repository root (PowerShell):
```powershell
git pull origin main
npx --yes supabase@2.118.0 start
npx --yes supabase@2.118.0 status -o json | python scripts/local_erp_test.py --provision
$config = npx --yes supabase@2.118.0 status -o json | ConvertFrom-Json
$key = if ($config.ANON_KEY) { $config.ANON_KEY } else { $config.PUBLISHABLE_KEY }
flutter pub get
flutter run -d chrome --dart-define=ERP_TEST=true --dart-define=ERP_TEST_URL=$($config.API_URL) --dart-define=ERP_TEST_KEY=$key
```
Use the generated local login shown by the provisioning command. Never use real company credentials or a service-role key in Flutter. Local data is separate. Existing cloud login remains unchanged. Do not expose the local API to the Internet. If you need a clean local test instance, use the CLI's local reset only after confirming the local project; never pass --linked, --remote or a hosted database URL.

## Acceptance scenarios
1. Company A and B: configure synthetic addresses/TRNs, starting numbers, PNG logo/stamp/signature. Verify separate numbering.
2. Customer with multiple contacts and projects, LPO optional. Upload a synthetic drawing.
3. Quotation 100 SQM × AED 100, approve. Revise before billing; check revision history and independent variations.
4. Issue 50% progress invoice (net AED 5,000 + AED 250 VAT), then 80% completion (net AED 3,000 + AED 150 VAT). Informational 90% with explicit AED 1,000 charge (+ AED 50 VAT), full remaining AED 1,000 (+ AED 50 VAT). Total AED 10,500. Only one invoice type per claim.
5. Receive AED 5,500, allocate AED 5,250 to first invoice, leave AED 250 credit. Allocate it later. Check company/customer/project balances and date-range statements.
6. Material invoice AED 5,000 + 250 VAT split 2,500 / 1,500 / 1,000 among three projects. Company gross total AED 5,250 only once. Admin AED 100 + 5 VAT separately. Verify export and expense attachment.
7. Release a payment allocation, then full-credit an unpaid issued invoice; verify restored net billing and signed statement events. Reverse only a synthetic failed receipt. Do not use receipt reversal for refunds.
8. Export all PDFs, inspect each page against provided quotation/invoice/statement design examples. Verify amount in words, line-level VAT, bank details, correct company assets. Replace logo and confirm old archived PDF stays identical. Verify XLSX totals and filters.
9. Verify unauthorized account and company access, sign-out, reload, and network interruption. Confirm no real cloud records/numbering were changed.

Record expected vs actual, PASS/FAIL, screenshot/error and document reference. Report failures before production. The CI smoke workflow exercises a fresh local stack, real HTTP and concurrent calls; it does not replace visual acceptance or a hosted backup restore drill.

For the M11 redesign, also follow [UI_ACCEPTANCE.md](UI_ACCEPTANCE.md) for visual and interaction checks across screen sizes.
