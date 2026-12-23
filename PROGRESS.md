# Zahi Karigar — build progress

Working notes for whoever continues this build. Updated: 2026-12-14.

## Layout
- `app/` — Flutter app (one codebase: Android "Zahi Karigar Mobile" + Windows "Zahi Karigar Pro").
- `license_generator/` — Zahi Tech License Generator (desktop Flutter app).
- `packages/zahi_license/` — pure Dart licence signing/verification + `zkl` CLI.
- `installer/` — Inno Setup scripts. `scripts/` — build and test scripts.
- `docs/` — all written deliverables (index in docs/README.md).
- `marketplace/server/` — phase 2 online marketplace: Cloudflare Worker + D1, customer web app, karigar portal, admin panel (docs/MARKETPLACE.md).

## Environment facts (development machine)
- Flutter 3.50.3 / Dart 3.14.3. Linux desktop builds work (GTK installed); both apps built and run under Xvfb.
- Android SDK download blocked (dl.google.com 403) → APK/AAB NOT built.
- Windows builds need a Windows PC → NOT built.

## Stage status
| Stage | Status |
|---|---|
| Database schema v1 (40 tables), migrations with safety copy, seed | done, tested |
| Services (all modules) | done, tested |
| UI screens EN/UR, RTL, phone + PC layouts | done, smoke-tested |
| Urdu translations (~1000 strings + patterns) | done, completeness test |
| PDFs (documents + 19 reports, A4/80/58 mm, EN/UR) | done, tested |
| Licensing package | done, 16 tests |
| License Generator app | done, 8 tests, Linux build driven end to end |
| Installers / build scripts | written, unverified (need Windows / Android SDK) |
| Phase 2 marketplace server + D1 schema + customer/karigar/admin web pages | done, 34 tests (API + jsdom UI), NOT deployed |
| App: optional Online orders screen (connect, rates, actions, chat, Add to my jobs) | done, 8 service + 4 screen tests |
| Alerts for new requests (server, web pages, app), share link + QR, area requests (karigar, customer, admin) | done 2026-12-13, server 42 tests, app 52 tests, NOT deployed |
| Docs (build, Drive, licensing, manuals EN/UR, technical, schema, tests, security, features, limitations) | done |

Latest full run (2026-12-14): app 59 tests + 2 skipped online tests, server 50 tests, all passed; the online
end-to-end test passed against the local server. Earlier run: 61 automated tests passed, 0 failed (see docs/TEST_REPORT.md).

## Phase 2 marketplace: next steps
- 2026-12-13: owner said yes. D1 zahi-karigar-market created (id in wrangler.toml); workflow Deploy marketplace ready;
  waits for the owner to add CLOUDFLARE_API_TOKEN and ADMIN_SETUP_KEY secrets and run it (docs/MARKETPLACE.md).
- Then: make the first admin, approve test karigars in Khairpur Tamewali, try on real phones.
- 2026-12-13: owner asked to finish other work before going live: built alerts, share link/QR and area requests
  (migration 0003). Not tested on real phones yet: browser notifications, Android notification while the app is in
  the background, QR scanning with a phone camera. Play Store and Cloudflare token: owner will do later.
- 2026-12-13: app version raised to 1.1.0 (was 1.0.0) so the new test APK can be told apart from the old one; Settings shows it.

## 2026-12-14: version 1.2.0, new design, customer app, email accounts, cloud backup
- Owner picked design "Bazaar Orange" (orange gradient, 3D tiles, rounded cards). New kit in `app/lib/ui/kit.dart`,
  colours in `theme.dart`, Inter font for English.
- First start asks Customer or Karigar (`welcome_screen.dart`). Customer app in `app/lib/ui/customer/`.
- Karigar: new setup wizard, login, phone bottom bar with + New job and a More sheet, dashboard, all forms (FormPage).
- Online: email sign-in, karigar sign-up from the app (`market_account.dart`), cloud backup (`cloud_backup_service.dart`,
  server `src/backups.js`, migration 0004). Free-plan limits: 5 MB per backup, 2 kept, 250 MB total.
- Bug fixed: on the phone layout, choosing a section from the More sheet did not change the screen.
- Tests: `test/new_ui_test.dart` (3 screen sizes × EN/UR), `test/online_e2e_test.dart` (run with ZK_E2E_URL).
- Still needs the owner: GitHub secrets + run Deploy marketplace, licence key, Android keystore, real-device tests.

## 2026-12-19: version 1.3.0, simpler for customers and karigars, fee plan
- Customers look around without an account; the request form makes the free account (name, mobile, password; email optional).
- Smart search: "AC thanda nahi" or "نل لیک" opens the right service (`guessService` in customer_app.dart); server search
  also matches service names in English and Urdu.
- One-tap messages for customers and karigars (`QuickReplies` in kit.dart); complaint with ready reasons (`askComplaint`).
- Fee plan (admin Settings): percent or fixed rupees per job, and first N jobs free. All 0 (free) until the owner picks.
  Shown to karigars on sign-up, Online orders and the web portal. `feePlan`/`commissionFor` in server util.js.
- Repo was made public by the owner on 2026-12-19; checked: no keys, passwords or tokens in it.
- Tests: server 52, app all pass (new: test/smart_test.dart). Not tried on a real phone yet. Server still not live.

## 2026-12-22: version 1.4.0, one interface on every screen
- Shared pieces in `app/lib/ui/cards.dart`: `ZkAppBar`, `RowCard`, `CardList`, `FilterRow`, `JobCard`, `JobSteps`, `niceDate`, `dueInfo`.
  Every list and top bar uses them. New screens should too.
- Home: money today, one search for customers/jobs/bills (`search_screen.dart`), "Needs attention", today's work, 7-day chart.
- Job page: four steps and one big next-step button; call, WhatsApp and map. Job form: short, ready problems per service
  (`jobProblems`), the rest under "More details".
- Phone bar: Home, Jobs, +, Customers, More. Online orders moved into More (with a badge) until the server is live.
- Fixed: `FormPage` hid all its fields behind the Save bar (since 1.2.0); detail labels were almost invisible; stock history
  showed "--1"; about 60 texts had no Urdu (now covered by the l10n test).
- No database change: shops keep their data when they update.
- `test/shots_test.dart` saves pictures of the screens (set ZK_SHOTS). Pushing a branch named `ui-*` runs
  `.github/workflows/preview.yml`: all tests plus those pictures on the branch `ui-shots`.

## 2026-12-23: version 1.4.1, full test round
- `crawl_test.dart` presses every button on every screen (about 450 per language) on a small phone. It found and we fixed:
  errors when a page is closed while a backup still runs (all pages), month calendar too tight, no message when WhatsApp
  cannot open, no message when camera or file access is refused.
- A fresh install can bring the shop back from a backup file (`FileRestoreScreen`). Sharing a backup shows the recovery key first.
- `scripts/test_online.sh` runs the app against a local copy of the online server; now part of every build.
- Stable Android signing through the secret `ZK_ANDROID_KEY` (docs/BUILD.md 2.2). The owner adds the secret.
- Online marketplace: not live yet, the owner will do it later.

## Next steps (need Zahi Tech / real devices)
1. Install Flutter + Android Studio + Visual Studio on a Windows PC; run `scripts/build_windows.ps1` and `scripts/build_android.sh`.
2. Create the licence signing key in the generator; back it up to USB; use its public key in builds.
3. Create the Android release keystore and keep it safe.
4. Device tests: camera, notifications, printers (A4 + thermal), WhatsApp, USB/E: backups, installer upgrade.
5. Optional: Google Drive setup (docs/GOOGLE_DRIVE_SETUP.md), Urdu proof-reading, Windows code signing certificate.

## Bugs found by tests and fixed
See docs/TEST_REPORT.md, "Bugs found by testing".

## 2026-12-12: GitHub builds
- Code is in the private repo sajji007/zahi-karigar.
- `.github/workflows/build.yml` runs all tests and builds the Android APK (test key), the Zahi Karigar Pro
  Windows setup and the License Generator Windows setup, then publishes them as the "Latest test build" release.
- Build fixes found on GitHub: Android compileSdk 37 (needed by flutter_local_notifications), JDK 21 for
  Android lint, Flutter installed with git on the Windows runner.
- Not yet tested on a real phone or PC. ZK_LICENSE_PUBKEYS repo variable not set yet (trial only).
