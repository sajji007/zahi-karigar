# Test report

Run on 12 December 2026 on the Linux development machine (Flutter 3.50.3, Dart 3.14.3).
Every number below is from an actual run. Nothing listed as passed was skipped.

## Results

| Suite | Command | Result |
|---|---|---|
| Licence package | `cd packages/zahi_license && dart test` | **16 passed**, 0 failed |
| App: static analysis | `cd app && flutter analyze` | 0 errors, 0 warnings, 11 style notes |
| App: all tests | `cd app && flutter test` | **36 passed**, 0 failed, 1 skipped (needs build keys, run below) |
| App: licence with build-time key | `flutter test test/license_build_key_test.dart --dart-define=...` | **1 passed** |
| License Generator: analysis | `cd license_generator && flutter analyze` | 0 errors, 0 warnings, 2 style notes |
| License Generator: tests | `cd license_generator && flutter test` | **8 passed**, 0 failed |
| **Total** | | **61 passed, 0 failed** |

Builds made on this machine: `flutter build linux --release` for the app and for the generator, both succeeded and
both programs were started on a virtual screen (screenshots taken). The generator was driven by mouse and keyboard:
key created, licence issued, file saved and logged; that file then activated the app built with the matching key.

## What the tests cover

**Business flow (12)**: customer numbering, duplicate phone detection, search, archive and delete protection; full AC
repair job → parts from stock → invoice → advance and part payments (duplicate payment blocked, overpayment refused) →
correct stock, cost and profit; unpaid invoice is receivable not cash; cancelled job returns parts; no negative stock
without permission; quotation draft → sent → approved offline → job and invoice; sold part returned; owner investment and
transfers are not profit; daily closing locks the day; purchase on credit with part payment and return; salary with
advance deduction and second payment blocked; all 19 reports build.

**Security, backup, licence (13)**: password and PIN login with lockout; technician and receptionist restrictions;
role customisation and last-owner protection; trial → read-only on expiry with data kept → activation with signed file,
wrong device and tampered files refused, clock moved back detected; recovery key visible only with restore permission;
encrypted backup, preview, wrong key, restore with safety copy; automatic backup retention; reopening without re-seeding;
transaction rollback on failure; database from a newer version refused; double booking detected; warranty claim opens a
repeat job and expired warranty refused; Urdu WhatsApp message opens `wa.me` with the right number.

**Urdu (3)**: every on-screen English text in the code has an Urdu translation; placeholders and the word RESTORE are
kept; labels and messages with numbers are translated.

**UI smoke (4)**: every screen, every detail page, settings pages and all 19 report views open without layout errors at
1366×768 (Windows size) and 400×860 (phone size), in English and Urdu (right-to-left checked), then the full app opens.

**PDF (2)**: invoice, receipt, quotation, job card, customer statement, warranty certificate and all 19 reports in English
and Urdu, on A4, 80 mm and 58 mm paper. Urdu invoice output was also checked by eye (text joined and right-to-left).

**Database upgrade (2)**: upgrade keeps data, adds the change and saves a safety copy first; a failing upgrade changes
nothing and keeps the copy.

**Licence package (16)**: signing and checking, tampering, unknown keys, device codes, expiry, grace, trial, clock
protection, key file encryption, licence ids, expiry per type, register file, damaged files give a clear error.

**License Generator (8)**: passphrase rules; create/unlock/wrong passphrase/no overwrite; issued licence verifies, works
only on its device, is logged; another key is not trusted; form validation and features; key backup and import;
safe file names; full window flow (create key, issue, register, signing key page, lock, wrong passphrase).

## Not tested (needs a real device or external setup)
APK/AAB and Windows builds and installers; camera; notifications; real printers; WhatsApp app opening; Android share
sheet; Google Drive sign-in and upload; USB/E: drive on Windows; upgrade over an installed older version; performance with
years of data on a low-end phone. See KNOWN_LIMITATIONS.md.

## Bugs found by testing and fixed during the build
- Role permission edit could lock the database (read outside its transaction).
- The first backup did not include its own recovery key.
- CSV export failed for reports without a totals row; currency parsing used an unsupported pattern.
- App crashed at start because of a theme font setting.
- Several screens overflowed on phone size or in Urdu (list trailing values, sidebar, dashboard tiles, licence banner).
- 18 texts had no Urdu translation.
- A damaged licence file raised a raw format error instead of a clear message.
- The License Generator crashed at start on a PC without a Documents folder.
- The recovery key could be read by any logged-in user through the service (screen already hid it).
- Password minimum was 6 in the logic but 8 on screen.
