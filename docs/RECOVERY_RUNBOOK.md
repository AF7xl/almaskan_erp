# Production recovery release gate

No backup retention or restore capability has been verified for the hosted ERP. Never restore over the live ERP as a test.

1. Confirm hosted database backup/PITR retention, RPO and RTO in the ERP project's dashboard, and record plan availability. Download an encrypted logical database export including auth records, membership, financial rows and migration state where supported. Store outside the source repository, with restricted access.
2. Export private Storage object bytes separately (company asset versions, drawings, expense evidence, issued PDFs). Database backups contain metadata, not object contents. Produce a manifest of bucket/path, byte count and SHA-256, with an encrypted backup. Keep access secrets out of the repository and application.
3. Restore to an isolated test project or controlled local recovery instance using the documented Supabase restore process. Restore object bytes through the supported Storage interfaces, not direct writes to storage.objects. Verify manifest, sample file downloads, login, RLS, number sequences, ledger totals, credit and outstanding balances. Compare row counts and sums to the source snapshot.
4. Document elapsed restore time, snapshot timestamp, discrepancies, and operator approval. Do not mark recovery verified until both database and object data restore successfully.
5. Before production: disable public signup in Authentication, enable leaked-password protection where available, require strong unique admin passwords, confirm approved tax treatment, both companies' actual TRNs and starting numbers, and perform independent acceptance. The current connector cannot change these hosted Auth settings or execute a safe isolated hosted restore.

References: https://supabase.com/docs/guides/platform/backups and https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore .
