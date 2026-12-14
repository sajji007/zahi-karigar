# Known limitations

## Not built or not tested on the development machine
- **No APK, AAB or Windows .exe/installer was produced.** The Android SDK could not be downloaded there and Windows
  programs cannot be built on Linux. Build commands are in BUILD.md and are complete but unverified.
- **Not tested on a real phone or Windows PC**: camera photos, notifications/reminders, printing to a real printer
  (A4 and thermal), WhatsApp opening, file sharing, USB backup folders, E: drive detection, installer upgrade.
  Linux desktop builds of both apps were started and used for screenshots; the generator was driven end to end there.
- **Google Drive backup**: code written, not working until Zahi Tech completes GOOGLE_DRIVE_SETUP.md, and never tested
  on a device. Do not advertise it until the checklist there passes. "Back up and share file" works without it.

## Design limits
- Single device: each phone or PC has its own database. There is no sync between devices yet (IDs are ready for it).
  Moving to a new device is done with backup and restore.
- Multi-user means several logins on the **same** device, not several devices.
- Licence checks are offline; see SECURITY_AUDIT.md finding 6 about clock tricks.
- The live database is not encrypted (backups are). See SECURITY_AUDIT.md finding 1.
- Reminders are local notifications: they only fire on the device that made the booking. Whether Windows shows them
  while the program is closed has not been tested.
- WhatsApp: messages are prepared and opened; the user presses send. There is no delivery tracking, by design.
- Thermal printing uses the system print dialog with 58/80 mm PDF pages; there is no direct ESC/POS printer driver.
- Barcode: typed in or read by a USB/Bluetooth scanner acting as a keyboard; there is no camera barcode scanner.

## Language
- Urdu translations were written for every screen, message and PDF by the developer (with machine help) and were
  checked automatically for completeness, not by a native proof-reader. Some wording may sound unnatural.
- In Urdu PDFs the table column order is not mirrored (the first column stays on the left), and item lines typed in
  English stay English.
- Customer names and notes are stored as typed; there is no transliteration between English and Urdu.

## Not included
- Online payments, SMS gateway, email sending from the app, iPhone/Mac builds.

## Online marketplace (phase 2, see MARKETPLACE.md)
- Built and tested but **not live**: no Cloudflare account, database or DNS has been set up yet.
- Customer side is a web app (PWA), not a Play Store app.
- No OTP/SMS check of phone numbers; karigars are checked by the admin before approval.
- Cash only; commission is recorded by hand in the admin panel.
- Alerts are not push notifications: the app checks every 2 minutes only while it is open or still running in the
  background (Android may close it); the web pages check every minute only while the page is open. No SMS.
- Browser notifications, background alerts on Android and QR scanning are not yet tried on real phones.
- Pages were tested with an automated browser engine (jsdom), not yet on real phones.
- The online session token is stored in the app's settings and is included in backups.
- Code signing certificate for Windows (paid).
- A separate customer-facing approval link for quotations (approval is recorded manually, offline, as specified).
- No password reset by email yet (needs a mail service). The admin can help a user who forgot the password.
- Cloud backup: at most 5 MB per backup, last 2 kept per account, 250 MB for everyone together (free plan limits).
  A bigger shop with many photos needs a paid storage plan later.
- The customer side of the app needs internet; only the karigar's shop app works offline.

