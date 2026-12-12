# Technical documentation

## Stack
- Flutter (stable 3.50) / Dart 3.14, one codebase for Android and Windows (Linux desktop is built for testing only).
- SQLite: `sqflite` on Android, `sqflite_common_ffi` on desktop. One database file, `zahi_karigar.db`.
- No server, no Firebase/Supabase, no paid service. Everything works offline.
- Free, commercially usable packages only (BSD/MIT/Apache-2.0; fonts under OFL and the Bitstream Vera/DejaVu licence).
  The app's **Settings → About → Open source licences** lists them all.

## Repository layout
```
app/                      Zahi Karigar (Mobile + Pro)
  lib/core/               money (paisa), quantities (milli-units), ids (UUID v4), clock, errors, permissions
  lib/data/               schema.dart (migrations), database.dart (open/upgrade/safety copy), seed.dart
  lib/services/           all business logic (no Flutter imports); services.dart wires them together
  lib/l10n/               tr() lookup, urdu.dart (Urdu strings + patterns for messages with numbers)
  lib/pdf/                invoice, receipt, quotation, job card, statement, warranty certificate, report PDFs
  lib/platform/           data folders, device code, file picking, Google Drive backup
  lib/ui/                 app state, theme, shell (sidebar/drawer, shortcuts), screens
  test/                   service, security/backup, UI smoke, Urdu, PDF, migration, licence tests
  tool/schema_doc.dart    writes docs/DATABASE_SCHEMA.md
license_generator/        Zahi Tech License Generator (desktop)
packages/zahi_license/    licence format, Ed25519 signing/checking, key file, zkl CLI
installer/                Inno Setup scripts
scripts/                  build and test scripts
docs/                     this documentation
```

## Architecture
- **Layers**: UI → services → SQLite. Screens never write SQL; services are the only place data changes.
  This is the repository/service pattern: each service owns its tables and exposes plain Dart methods.
- **Context**: every service shares a `ServiceContext` with the database, clock, the logged-in `Session`
  (user, role, permissions, staff link) and the licence write-block reason.
- **Permissions** are checked at the start of every service method (`require(perm)`), and write methods also call
  `requireWritable(perm)`, which refuses changes while the app is read-only (expired licence, clock moved back).
  Hiding buttons in the UI is only a convenience; the service check is the real one.
- **Transactions**: every operation that touches more than one row runs inside one SQLite transaction (for example
  invoice + stock + ledger + audit). Inside a transaction only the transaction handle is used.
- **Audit log**: logins, failed logins, creates/edits/voids, role changes, restores, licence events are written to
  `audit_log` inside the same transaction as the change.
- **IDs**: UUID v4 text primary keys everywhere (ready for future cloud sync). Human numbers (CUS-00001, JOB-00001,
  QT-00001, INV-00001, CN-00001, RCP-00001, PUR-00001, WC-00001...) come from the `sequences` table inside the same transaction.

## Money and accounting
- Money is integer **paisa** (`*_minor` columns); quantities are integer thousandths (`*_milli`); tax is basis points.
  No floating point is used for money.
- Double-entry ledger (`ledger_accounts`, `journal_entries`, `journal_lines`); every entry balances or is refused.
  Chart of accounts: 1000 cash, 1010 bank, 1020/1021 JazzCash/Easypaisa, 1100 customers owe (receivable),
  2000 suppliers owed (payable), 3000 owner capital, 4000 service revenue, 5000 cost of parts, expense categories.
- Unpaid invoices sit in receivables, not cash. Owner investment goes to capital, not income.
- Mistakes are corrected by **reversal** entries, never by deleting rows.
- Payments carry an **idempotency key**; saving the same payment twice returns the first one.
- **Daily closing** locks a date; back-dated changes need the `finance.backdate` permission.
- Stock uses **weighted average cost**; stock cannot go negative without `inventory.allow_negative`.

## Licensing
See `LICENSING.md`. Format `ZKL1`: JSON `{format, kid, payload(base64 JSON), sig(base64 Ed25519)}`. Public keys reach
the app through `--dart-define=ZK_LICENSE_PUBKEYS=KID:BASE64[;KID2:BASE64]`. The app stores the latest time it has
seen; if the clock is more than 48 h behind it, writes are blocked until it is corrected. Expiry never deletes data.

The generator keeps the private key in `zahi_signing.zkkey` (format `ZKKEY1`): Ed25519 seed encrypted with AES-256-GCM,
key from PBKDF2-HMAC-SHA256 (200,000 iterations) of the passphrase.

## Backups
`.zkbak` file: first line `ZKBAK1`, second line a JSON header (business name, created time, schema version, record counts,
KDF parameters, salt, nonce, SHA-256 of the plain data), then the database gzip-compressed and encrypted with
AES-256-GCM. Key: PBKDF2-HMAC-SHA256, 120,000 iterations, from the business **recovery key** (20 random characters).
Restore: decrypt and check → show preview → user types `RESTORE` → safety backup of current data → replace database →
reopen and log in again. Automatic backups keep the newest N files; manual and safety backups are never pruned.

## Database upgrades
`schema.dart` holds a list of migrations; the version is the list length. `AppDatabase.open` copies the database to a
safety file, runs new steps in one transaction, records the app and schema version in `app_versions`, and on failure
rolls back and reports where the safety copy is. Tested in `test/migration_test.dart`.

## Languages and layout
`tr('English text')` returns the Urdu string from `urdu.dart` when Urdu is chosen, or the English text.
Messages that contain numbers or names use regular-expression patterns. In Urdu the whole app switches to
right-to-left; Urdu text uses Noto Naskh Arabic. A test fails the build if any English string in the code has no Urdu.
PDFs are also produced in Urdu (right-to-left, shaped text).

## Platform notes
- Android: package `pk.zahitech.zahi_karigar`; permissions: notifications, exact reminders after reboot, internet (Drive
  only), camera via the system picker. WhatsApp is opened with `wa.me` links or the share sheet; no automation.
- Windows: `ZahiKarigarPro.exe`; data in `%APPDATA%\Zahi Tech\Zahi Karigar Pro`; window 1366×800; keyboard shortcuts.
- Device code: a hash of the platform's install/device id, shown as `XXXX-XXXX-XXXX-XXXX`.

## Adding a feature (checklist)
1. Add tables/columns as a **new** migration.
2. Put the logic in a service with `require`/`requireWritable` and audit calls; use one transaction.
3. Add the screen; wrap every visible string in `tr()` and add Urdu to `urdu.dart` (`flutter test test/l10n_test.dart` will tell you what is missing).
4. Add tests; run `scripts/run_all_tests.sh`.
