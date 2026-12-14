# Zahi Karigar online marketplace (phase 2)

Status on 2026-12-13: built and tested; the owner said yes to going live. The database exists on Cloudflare; the site
goes live when the owner adds the Cloudflare token to GitHub (see Going live). Nothing costs money.

## What it does
- **Customers** (web app, works on any phone browser, Urdu by default, can be added to the home screen):
  search karigars by kaam (category) and area, see rating, reviews, jobs done and visit fee, send a request with
  the problem, address, time and an optional offered rate, agree the rate (karigar sends a rate, customer accepts
  or offers another), chat inside the request, see the karigar's phone only after the booking is confirmed,
  cancel, rate and review after completion, and file a complaint.
- **Karigars**: register on the website (name, phone, kaam, areas, visit fee, experience). The account stays
  *pending* until the admin approves it. In the Zahi Karigar app an optional **Online orders** screen connects to
  that account: see new/open/closed requests, send a rate or accept the customer's rate, decline, start, mark done,
  chat, switch "available for new work" on or off, and **Add to my jobs**, which copies a confirmed booking into the
  offline app as a customer (reused when the phone number matches) and a visit job.
- **Admin panel** (`/admin`): approve, reject, suspend or verify karigars; block users; see all bookings with their
  history; resolve complaints; hide reviews; edit kaam and area lists; set commission (0% at start) and other
  settings; record commission paid in cash; audit log.
- Starts with two areas: Khairpur Tamewali (city) and nearby villages. More areas are added in the admin panel.
- **Alerts for new requests** (no SMS, no paid service): the web pages and the app ask the server
  (`GET /api/me/updates?since=…`) what the other side did since the last look: a new request, a rate accepted or
  offered, a cancellation, a message. The karigar portal and customer app check every minute while the page is open
  and can show a browser notification once the user presses "Turn on alerts"; the page title shows how many requests
  wait for an answer. The Zahi Karigar app checks every 2 minutes while it is open or still running in the background
  (Android and Windows) and shows a phone/desktop notification; it can be turned off on the Online orders screen.
- **Share link and QR code**: every approved karigar has `https://karigar.zahi.pk/k/<id>`, a small page that shows
  well in WhatsApp (name, kaam, areas, rating; never the phone number) and opens the profile to send work. The
  portal and the app have "Share on WhatsApp", "Copy link" and a QR code (`/k/<id>/qr.svg`, can be downloaded and
  printed for the shop; the app draws it on screen for a customer to scan).
- **New areas**: a karigar (portal or app) or a logged-in customer can ask for a mohalla or village that is not in
  the list (at most 3 open asks each). The admin sees them under **Area requests** and either adds a new area, links
  an area that already exists under another spelling, or does not add it with a note. A karigar who asked is put in
  the area automatically.

## App version 1.2.0: one app for customers and karigars, email accounts, cloud backup (2026-12-14)
- On first start the app asks **"Customer or Karigar?"**. A customer gets an online-only shopping-style app: search by
  kaam and area, karigar profile, send a request (kaam, area, when, problem, address, offered rate), My requests,
  agree the rate, chat, call/WhatsApp after the booking is confirmed, review, report a problem, account page.
  A karigar gets the offline shop app (new shop, or bring the shop back from the cloud on a new device).
- **Email accounts**: customers and karigars can sign up and sign in with email or mobile number and a password.
  Karigars can also make their online account from inside the app (Online orders → Make my online account).
  There is no "forgot password" by email yet, because sending mail needs a mail service.
- **Cloud backup** (Backup & Restore → Cloud backup) uses the karigar's online account and runs on the Cloudflare
  free plan, stored in the same D1 database:
  - the app encrypts the backup on the phone/PC first; the server only stores the locked file, in 512 KB parts;
  - at most 5 MB per backup, the last 2 backups are kept per account, and all backups together are capped at
    250 MB (setting `BACKUP_TOTAL_MB`), well inside the free 500 MB D1 database; over the cap the server says
    "storage full";
  - the recovery key can be saved online locked with the account password, so a new device can restore with just
    the email and password; the app checks the file's fingerprint after download;
  - automatic upload after the daily local backup can be switched on in the app.
- Server change: migration `0004_email_cloud_backup.sql` (applied by the Deploy marketplace workflow).

## Not included on purpose
- No push service (Firebase) yet: alerts come only while a page or the app is open or running. When Android closes
  the app, alerts stop until it is opened again. Firebase push needs a Firebase project of Zahi Tech's own.
- No online payments. Customers pay the karigar in cash; commission (if switched on) is recorded by the admin.
- No SMS/OTP codes (they cost money). The admin checks a karigar by phone or in person before approving.
- The offline app works exactly as before when Online orders is not connected; it never goes online by itself.

## Where the code is
- `marketplace/server/` — Cloudflare Worker (`src/`), D1 database migrations (`migrations/`), web pages
  (`public/`: customer app `/`, karigar portal `/karigar`, admin `/admin`), tests (`test/`), local server (`dev/`).
- `app/lib/services/marketplace_service.dart`, `app/lib/ui/screens/market_screen.dart`, `market_extras.dart`
  (share, QR, area requests) and `app/lib/ui/market_alerts.dart` — the app side.

## Run it on a computer (no internet needed)
```
cd marketplace/server
npm ci
npm test            # 42 tests
npm run dev         # http://localhost:8787  (admin setup key: local-setup-key-123456)
```
First admin: open http://localhost:8787/admin and use "First-time setup" with the setup key.

## Going live
Done on 2026-12-13: the D1 database `zahi-karigar-market` was created in the Cloudflare account (no tables yet) and
`wrangler.toml` points at it with the custom domain `karigar.zahi.pk`. The workflow `Deploy marketplace` does the rest
(tables, Worker, domain, admin setup key) as soon as the repository has a Cloudflare token. Free plan is enough.

Owner's steps (one time):
1. Cloudflare dashboard > My Profile > API Tokens > Create Token > template "Edit Cloudflare Workers".
   Add the permissions Account > D1 > Edit and Zone > DNS > Edit. Account: your account. Zone: zahi.pk. Create it
   and copy the token (it is shown once).
2. GitHub > sajji007/zahi-karigar > Settings > Secrets and variables > Actions > New repository secret:
   - `CLOUDFLARE_API_TOKEN` = the token from step 1.
   - `ADMIN_SETUP_KEY` = any long text of your own (at least 16 characters). It is used once, to make the first admin.
3. GitHub > Actions > Deploy marketplace > Run workflow. When it is green, open https://karigar.zahi.pk/admin,
   choose "First-time setup", enter the setup key, your name, phone and an admin password.
4. Afterwards you can delete the `ADMIN_SETUP_KEY` secret; first-time setup also stops working once an admin exists.
5. Later updates go live only when you run Deploy marketplace again; pushing code never deploys by itself.

## Security notes
- Passwords: PBKDF2-SHA256, 100,000 rounds. Sessions are random tokens stored hashed; 60 days (12 hours for admin).
- 5 wrong passwords lock the login for 15 minutes. Other websites cannot call the API from a browser.
- Phone numbers are hidden until a booking is confirmed. Reviews show the customer's first name only.
- The app keeps its online session token in its settings table, so it is inside app backups. Anyone who restores
  a backup could use the online account until the token expires or the owner presses Disconnect (which ends it).
