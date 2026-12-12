# Security audit report

Scope: Zahi Karigar app (`app/`), License Generator (`license_generator/`), licence package (`packages/zahi_license/`).
Method: code review by the developer plus automated tests. **This is a self-review, not an independent penetration test.**
Date: 12 December 2026.

## Summary

| Area | Result |
|---|---|
| Secrets in source code | None found. No private keys, passwords, keystores or client secrets in the repository. |
| Licence private key | Only in the generator's encrypted key file on Zahi Tech's PC. Apps contain public keys only. |
| Passwords and PINs | Salted PBKDF2-HMAC-SHA256 hashes; lockout after 5 wrong attempts for 5 minutes. |
| Role-based access | Checked inside every service method, not only in the UI. Tested. |
| SQL injection | All user values are bound parameters. No user text is put into SQL strings. |
| Backups | AES-256-GCM, key from the recovery key; tamper detected; restore needs confirmation and makes a safety copy first. |
| Licence files | Ed25519 signatures; altered, damaged, wrong-key and wrong-device files refused with a clear message. |
| Messaging | WhatsApp opened for the user to press send; no automation, no bulk sending, no unofficial API. |
| Cloud | No server. Google Drive (optional) uses the customer's own account with the `drive.file` permission only. |

## Checks performed

1. **Secret scan**: searched the whole repository for private key blocks, `client_secret`, keystore passwords,
   Google API keys, `.jks`, `.keystore`, `key.properties` and `*.zkkey` files. Nothing found (the only match is the
   placeholder in BUILD.md). `.gitignore` files exclude `key.properties`, keystores, `*.zkkey`, `*.key`, the issued
   licence register and issued licence files.
2. **SQL**: reviewed every `rawQuery`/`query`/`where` in `lib/services`. The only string-built parts are fixed table
   names and fixed numbers chosen by the code; search text goes through `?` parameters.
3. **Authorisation**: every public service method starts with `require(...)`; every write also calls
   `requireWritable(...)` (blocked when the licence is expired or the clock was moved back). Tests cover a technician
   being refused finance actions, technicians seeing only their own jobs, and the owner never losing permissions.
4. **Accounting integrity**: journal entries must balance; payments have idempotency keys; voids are reversal entries;
   closed days are locked. Tests cover duplicate payments, overpayment, voiding and day closing.
5. **Licence**: tests cover tampered payload, damaged base64 and JSON, unknown key, wrong device, clock moved back,
   expiry to read-only without data loss, and a real file made in the generator window accepted by the app built with
   that key. During this audit a malformed file was found to raise a raw format error instead of a licence error; fixed and tested.
6. **Backups**: tests cover encryption (customer names not visible in the file), wrong key, integrity check,
   restore with safety copy, retention, and that only users allowed to restore can see the recovery key
   (this rule was missing at service level and was added during the audit).
7. **Generator**: refuses to overwrite an existing key, refuses a wrong passphrase, checks each licence with its own key
   before saving, locks after 15 minutes idle, keeps no plain private key on disk.

## Findings and recommendations

| # | Finding | Risk | Status |
|---|---|---|---|
| 1 | The SQLite database itself is not encrypted on the device. Anyone with full access to the Windows user account or a rooted/unlocked phone can copy it. Backups are encrypted. | Medium | Open. Rely on Windows login / phone screen lock. Future: SQLCipher (free) for the live database. |
| 2 | The backup recovery key is stored inside the database so the app can make backups without asking. Combined with #1, someone who copies the database also has the key, but they would already have the data. | Low | Accepted. |
| 3 | Password hashing uses 60,000 PBKDF2 iterations to stay fast on low-end phones with pure-Dart crypto. Current guidance for PBKDF2-SHA256 is higher (around 600,000). | Low–Medium | Open. The hash stores its iteration count, so a later version can raise it and re-hash on next login. |
| 4 | A 4-digit PIN can be guessed online slowly (5 tries per 5 minutes) and offline quickly from a copied database. | Low | Accepted; PIN is optional. Recommend 6 digits for owners. |
| 5 | Minimum password length was 6 in the service while the screen said 8. | Low | Fixed: 8 everywhere. |
| 6 | Offline licence clock protection can be defeated by a determined person who resets the device clock and the app's stored time together. | Low (business risk only) | Accepted; inherent to offline licensing. |
| 7 | The Windows program and installer are not code-signed, so Windows SmartScreen will warn. | Low | Open; needs a paid certificate (not added without approval). |
| 8 | No independent penetration test or device testing yet. | — | Recommended before wide release. |

No finding allows a licence to be forged, a backup to be read without its key, or a user to act beyond their role
through the app.
