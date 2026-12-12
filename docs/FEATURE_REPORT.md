# Feature completion report

Status words used here:
- **Implemented**: the feature exists in the code and is reachable from the screens.
- **Tested and passed**: an automated test or a run on this machine exercised it and passed.
- **Tested and failed**: a test ran and failed (none at the time of writing; bugs found earlier were fixed and re-tested).
- **Not tested**: no test has exercised it yet, usually because it needs a real phone, Windows PC or printer.
- **External configuration required**: needs something only Zahi Tech can provide (keys, Google project, certificate).

## Modules

| # | Module | Implemented | Tested and passed | Not tested | External configuration | Remaining work |
|---|---|---|---|---|---|---|
| 1 | Service categories (23, configurable, EN/UR, sub-categories) | Yes | Seed, category page opens (EN/UR), used in jobs and reports | — | — | — |
| 2 | First-launch setup wizard (individual / business) | Yes | First step shown in a real Linux window | Full wizard run not automated | — | Run once on each device type |
| 3 | Dashboard | Yes | Opens at phone and PC size in EN/UR | Figures checked only through the services they use | — | — |
| 4 | Customers (IDs, duplicates, addresses, equipment, statement, archive, CSV) | Yes | Business-flow and UI tests | — | — | — |
| 5 | Job cards (3 types, 11 statuses, history, parts, photos, print/PDF) | Yes | Full repair flow, cancel returns stock, job card PDF EN/UR | Camera/gallery photos on a device | — | Device test |
| 6 | Bookings (day/week/month, availability, reschedule, conflicts, reminders) | Yes | Double booking detected; screens open | Notifications firing on Android/Windows | — | Device test |
| 7 | Quotations (Draft/Sent/Approved/Rejected/Expired, to job/invoice, offline approval) | Yes | Full flow test, PDFs | — | — | — |
| 8 | Invoices and receipts (numbering, logo, discount, tax, advance, part payments, credit notes, refunds, A4 + 58/80 mm, WhatsApp, 6 methods, no duplicate payment) | Yes | Business-flow tests, PDFs on all paper sizes EN/UR | Real thermal/A4 printer; WhatsApp share on device | — | Printer test |
| 9 | Khata / accounts (cashbook, ledgers, transfers, daily closing, P&L, cash flow, integer paisa) | Yes | Receivable vs cash, investment not profit, closing lock, reports | — | — | — |
| 10 | Inventory (SKU/barcode, auto deduct/reverse, no negative, valuation, history) | Yes | Stock flow, negative stock rule, return, valuation | Physical barcode scanner | — | — |
| 11 | Suppliers and purchases | Yes | Credit purchase, part payment, return | — | — | — |
| 12 | Staff (salary, commission, attendance, advances, performance) | Yes | Commission, advance deduction, double salary blocked, performance report | Attendance screen only opened, not exercised by a test | — | — |
| 13 | Users and roles (Owner, Manager, Accountant, Receptionist, Technician; enforced in logic) | Yes | Permission tests, role editing, last-owner protection | — | — | — |
| 14 | Warranty and service history | Yes | Claim opens repeat job, expired refused, certificate PDF | — | — | — |
| 15 | WhatsApp templates EN/UR, manual send | Yes | Urdu message and `wa.me` link built correctly; template screen opens | Opening WhatsApp on a phone/PC | — | Device test |
| 16 | Reports (19) with PDF/CSV/print/share | Yes | All 19 build, export CSV, print to PDF EN/UR on 3 paper sizes | Sending to a printer | — | — |
| 17 | Android backup (local, share, Google Drive with customer's own account, encrypted) | Yes | Encryption, preview, restore, retention (service level) | Google Drive sign-in/upload/download; share sheet | **Google Cloud OAuth clients** (GOOGLE_DRIVE_SETUP.md) | Setup, then device checklist |
| 18 | Windows backup (auto, E: preference, USB, retention, preview, safety copy, typed confirmation) | Yes | Same service tests | E: drive and USB on a real Windows PC | — | Windows test |
| 19 | Licensing (trial, lifetime, timed, monthly, annual, features, device, offline, clock checks, read-only on expiry) | Yes | 16 package tests + app tests + real generator file accepted | On real Android/Windows device codes | **Your signing key + public key in builds** | Create key, build with it |
| 20 | License Generator (Windows) | Yes | 8 tests; Linux build driven end to end | Windows build | Key backup to USB | Build on Windows |
| 21 | Updates (same APK key, installer upgrade, migrations, backup before migration) | Yes | Migration success and failure tests | Installing an update over an older APK/installer | **Android release keystore** | Device test |
| 22 | UI (blue/white, large text, sidebar, shortcuts, search, light/dark, EN/UR, RTL, no placeholders) | Yes | Every screen at 2 sizes × 2 languages, RTL checked; real Linux window | Dark mode and keyboard shortcuts not exercised by tests | — | — |
| 23 | Security (hashing, PIN, auto lock, RBAC, audit log, transactions, encrypted backups) | Yes | See SECURITY_AUDIT.md and TEST_REPORT.md | Penetration test | — | Findings 1, 3, 7 in the audit |

## Deliverables

| # | Deliverable | Status |
|---|---|---|
| 1 | Source code | Done: `app/`, `license_generator/`, `packages/zahi_license/` |
| 2 | Android APK | **Not built** (Android SDK unavailable here). Command in BUILD.md, unverified |
| 3 | Android AAB | **Not built**, same reason |
| 4 | Windows exe + installer | **Not built** (needs Windows). Inno Setup script and PowerShell build script ready, unverified |
| 5 | License Generator | Source done and tested; Windows build/installer not made here |
| 6 | Database schema and migrations | `docs/DATABASE_SCHEMA.md` (40 tables), migration system tested |
| 7 | Translations | `app/lib/l10n/urdu.dart`, completeness tested |
| 8 | Tests | 61 automated tests passing; `scripts/run_all_tests.sh` |
| 9 | Build and install instructions | `docs/BUILD.md` |
| 10 | Google Drive setup | `docs/GOOGLE_DRIVE_SETUP.md` |
| 11 | User manual | `docs/USER_MANUAL.md` (English), `docs/USER_MANUAL_UR.md` (Urdu) |
| 12 | Technical documentation | `docs/TECHNICAL.md`, `docs/LICENSING.md` |
| 13 | Security audit report | `docs/SECURITY_AUDIT.md` (self-review) |
| 14 | Feature completion report | This file |
| 15 | Known limitations | `docs/KNOWN_LIMITATIONS.md` |
