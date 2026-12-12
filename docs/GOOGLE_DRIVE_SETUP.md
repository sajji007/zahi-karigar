# Google Drive backup setup (Android)

Status: **code written, not yet working until you complete this setup, and not tested on a phone.**
Until this is done, the app's Google Drive card says it is not set up. Customers can still use
**Backup & Restore → Back up and share file** and pick the Google Drive app, which needs no setup at all.

## How it works

- Each customer signs in with **their own** Google account. Backups go to **their own** Drive, in a folder named
  `Zahi Karigar Backups`. Zahi Tech never sees or stores anyone's backups and no shared developer Drive is used.
- The app asks only for the `drive.file` permission: it can see files it created itself, nothing else in the Drive.
- Backups are encrypted on the phone (AES-256-GCM) before upload. Google only stores the encrypted `.zkbak` file;
  restoring needs the business's recovery key.
- Upload is manual (the customer presses the button). There is no background upload.

## What Zahi Tech needs to set up once

You need a Google account for Zahi Tech's Google Cloud project. Google Cloud is free for this use; no paid service is needed.

1. Go to https://console.cloud.google.com/ and create a project, for example "Zahi Karigar".
2. **APIs & Services → Library**: enable **Google Drive API**.
3. **APIs & Services → OAuth consent screen** (Google Auth Platform → Branding/Audience):
   - User type: **External**.
   - App name "Zahi Karigar", support email, developer contact email, app logo (optional).
   - Scopes / Data access: add `.../auth/drive.file`.
   - While in **Testing** mode only the Google accounts you add as test users can sign in (up to 100).
     To let every customer sign in, press **Publish app**. Google may ask for verification of the app's
     branding (privacy policy link, home page). Check Google's current requirements at that time.
4. **Credentials → Create credentials → OAuth client ID → Android**:
   - Package name: `pk.zahitech.zahi_karigar`
   - SHA-1 certificate fingerprint of your **release** keystore:
     `keytool -list -v -keystore zahi-karigar-release.jks -alias zahikarigar`
   - If you publish on Google Play with Play App Signing, create a second Android client with the SHA-1 of
     Play's **app signing key** (Play Console → Setup → App signing).
   - For testing debug builds, add one more with the debug keystore SHA-1 (`~/.android/debug.keystore`, password `android`).
5. **Credentials → Create credentials → OAuth client ID → Web application** (name "Zahi Karigar server").
   Copy its **Client ID** (ends in `.apps.googleusercontent.com`). No secret is needed by the app; do not put any client secret in the app.
6. Build the app with that Web client id:

```bash
flutter build apk --release \
  --dart-define=ZK_LICENSE_PUBKEYS=KID:BASE64 \
  --dart-define=ZK_GOOGLE_SERVER_CLIENT_ID=1234-abc.apps.googleusercontent.com
```

A client id is not a secret: it identifies the app to Google, not anyone's Drive.

## Testing checklist (on a real phone)

- [ ] Backup & Restore shows the Google Drive card without the "not set up" message.
- [ ] **Back up to Google Drive** opens the Google account picker the first time, then shows "Signed in as" with the account.
- [ ] It creates `Zahi Karigar Backups/<file>.zkbak` in that account's Drive (check at drive.google.com).
- [ ] **Restore from Google Drive** lists it; choosing it shows the restore preview.
- [ ] Sign out, sign in with a second Google account: it does not see the first account's files.
- [ ] Airplane mode: a clear error, no crash, local backup still works.

Only after these pass should Google Drive backup be described to customers as working.

## Windows

Windows has no Drive sign-in in the app. Use a USB drive or another disk (the app prefers the E: drive),
or put the backup folder inside a folder that the Google Drive for desktop program syncs.
