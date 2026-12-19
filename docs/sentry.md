# InfitBooks error monitoring

Sentry groups app failures for the developer. Customers continue using InfitBooks. Reporting is off unless a public Sentry Cloud client DSN is supplied at build time.

## Connect a local preview

1. Create a Sentry Cloud project for Flutter and name it infitbooks-test. Use the existing integration in this repository. Skip the automatic installation wizard.
2. In project settings, open **Client Keys (DSN)** and copy the public HTTPS DSN. Never supply a personal or organization auth token.
3. Start Docker Desktop. From the project folder, use the same PowerShell window for these commands.

```powershell
$env:SENTRY_DSN = Read-Host 'Paste the public Sentry DSN'
$env:ERP_SENTRY_TEST = 'true'
.\scripts\start_preview.ps1 -View erp
```

4. Check Sentry Issues with environment **local** and search for `operation:connectivityTest`. This synthetic event runs once per local startup when the flag is on. It does not create an invoice or crash the app. If missing, check that the DSN matches the project, browser blockers allow the ingestion domain and project filters accept local events.
5. Stop Flutter. Run `Remove-Item Env:ERP_SENTRY_TEST` and start the preview again for normal monitoring. To disable reporting, remove `Env:SENTRY_DSN` and rebuild.

## Production and triage

Use separate test and production projects. Add the approved public DSN and a stable release identifier to the existing environment-specific Flutter build with `--dart-define=SENTRY_DSN=...` and `--dart-define=ERP_RELEASE=infitbooks@COMMIT_SHA`. Keep auth tokens out of client builds. Review data retention and IP handling with the project owner. For web builds allow the specific ingestion host in the site's connection policy. Configure project notifications for new and regressed issues. No alert destination is configured in this repository.

Search by operation such as `invoiceSave`, `invoiceLoad`, `documentIssue`, `designSave`, `sandboxRequest` or `liveRequest`. Confirm the release, reproduce with synthetic data and add a regression test. A save failure does not establish whether the database committed. Check the original record before retrying.

## Boundaries

The Dart SDK receives fixed operation and error categories, target platform, release, environment and available app source coordinates. No exception text, raw stack, financial fields, URLs, screenshots, session recordings, user IDs or form values are attached. The service can still receive normal network metadata such as a source IP. Minified builds may have no source coordinates. Demo builds are excluded.

Repeated identical failures are suppressed for one minute with a maximum of 20 distinct reports per minute and four pending captures. Counts are sampled. Delivery is best effort and failures never trigger business retries. The integration covers Flutter framework errors, startup, uncaught asynchronous Dart failures and selected caught actions. It does not detect every silent failure, native process crash, stalled request or backend-only error. It cannot patch code automatically.

Run `flutter test test/incident_monitor_test.dart` to inspect the outgoing SDK payload with a mock HTTP client. Tests use no real project.
