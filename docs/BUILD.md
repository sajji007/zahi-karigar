# Building and installing Zahi Karigar

This repository holds three programs:

| Folder | Program | Platforms |
|---|---|---|
| `app/` | Zahi Karigar: **Mobile** on Android, **Pro** on Windows (one shared codebase) | Android, Windows (Linux builds for testing) |
| `license_generator/` | Zahi Tech License Generator (stays on Zahi Tech's own PC) | Windows (Linux builds for testing) |
| `packages/zahi_license/` | Licence format, signing and checking, plus the `zkl` command line | Pure Dart |

> **Easiest way: GitHub builds them for you.** Every push to `main` runs `.github/workflows/build.yml` on
> GitHub. It runs all tests, builds the Android APK (test key) and both Windows setups, and puts them on the
> repository's **Releases** page as **Latest test build**. Nothing needs to be installed on your PC for this.
> The steps below are only needed to build on your own PC, or for the Play Store release later.
>
> To make the app accept your licences: open License Generator > Signing key, copy the value after
> `ZK_LICENSE_PUBKEYS=`, then in GitHub open Settings > Secrets and variables > Actions > Variables and add a
> variable named `ZK_LICENSE_PUBKEYS` with that value. The next build uses it. Without it the app runs only in
> its 30-day trial. The public key is not secret; never put the `.zkkey` file or its passphrase on GitHub.
>
> GitHub builds use a test (debug) Android key. For the Play Store, a release keystore is needed (section 2.2);
> it must be added as encrypted GitHub secrets, never committed.

## 1. Tools to install

| Tool | Version | For |
|---|---|---|
| Flutter SDK | 3.50 or newer (stable) | everything |
| Android Studio + Android SDK, JDK 17 | current | Android builds |
| Visual Studio 2022 with "Desktop development with C++" | current | Windows builds |
| Inno Setup 6 | 6.3 or newer | Windows installers |

Check with `flutter doctor`.

## 2. One-time setup

### 2.1 Licence signing key (do this first)

1. Build or install the License Generator (section 5) on Zahi Tech's own PC.
2. Open it, create a new signing key with a long passphrase, and save a backup copy of the key to a USB drive.
3. Open **Signing key** and copy the line `--dart-define=ZK_LICENSE_PUBKEYS=KID:BASE64`.

Every app build needs this public key. It can only check licences, so it is safe to keep in build scripts.
The private key file (`*.zkkey`) must never be copied into the app, a repository, or any customer machine.
Key rotation: pass several keys separated by `;` (`KID1:KEY1;KID2:KEY2`).

### 2.2 Android release keystore (one keystore, forever)

**GitHub builds:** add the repository secret `ZK_ANDROID_KEY` (Settings > Secrets and variables > Actions). Its value is one
line, `password:base64 of the PKCS12 key file` with the alias `zahi`. `scripts/android_key.sh` uses it, and every APK then
installs over the one before. The first signed APK still needs the old test app removed once. Keep a copy of the line
offline: if it is lost, installed apps can never be updated again.

**Own PC:**

Android only installs an update if it is signed with the same key as the version already installed.

```bash
keytool -genkey -v -keystore zahi-karigar-release.jks -keyalg RSA -keysize 4096 -validity 10000 -alias zahikarigar
```

Create `app/android/key.properties` (already ignored by git):

```properties
storePassword=...
keyPassword=...
keyAlias=zahikarigar
storeFile=C:/secure/zahi-karigar-release.jks
```

Keep the `.jks` file and both passwords in two safe places. If they are lost, existing customers cannot
receive updates; they would have to back up, uninstall and reinstall.
Without `key.properties` a release build falls back to the debug key (only for testing; `scripts/build_android.sh` refuses).

## 3. Android: Zahi Karigar Mobile

```bash
export ZK_LICENSE_PUBKEYS="KID:BASE64"
export ZK_GOOGLE_SERVER_CLIENT_ID="1234-abc.apps.googleusercontent.com"   # optional, see GOOGLE_DRIVE_SETUP.md
./scripts/build_android.sh 1.0.0 1
```

or by hand:

```bash
cd app
flutter pub get
flutter test
flutter build apk --release --build-name=1.0.0 --build-number=1 --dart-define=ZK_LICENSE_PUBKEYS=$ZK_LICENSE_PUBKEYS
flutter build appbundle --release --build-name=1.0.0 --build-number=1 --dart-define=ZK_LICENSE_PUBKEYS=$ZK_LICENSE_PUBKEYS
```

Outputs:
- APK (direct install, WhatsApp/USB): `app/build/app/outputs/flutter-apk/app-release.apk`
- AAB (Google Play): `app/build/app/outputs/bundle/release/app-release.aab`

Package name: `pk.zahitech.zahi_karigar`. Minimum Android version follows Flutter's default (Android 7.0, API 24, at the time of writing).

Install on a phone: copy the APK, open it, allow "install unknown apps" for the file manager or WhatsApp when Android asks.

## 4. Windows: Zahi Karigar Pro

On a Windows 10/11 PC, in PowerShell:

```powershell
$env:ZK_LICENSE_PUBKEYS = "KID:BASE64"
.\scripts\build_windows.ps1 -Version 1.0.0
```

This runs the tests, builds both Windows programs and both installers. By hand:

```powershell
cd app
flutter pub get
flutter build windows --release --build-name=1.0.0 --build-number=1 "--dart-define=ZK_LICENSE_PUBKEYS=$env:ZK_LICENSE_PUBKEYS"
cd ..
& "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" /DAppVersion=1.0.0 installer\zahi_karigar_pro.iss
```

- Program folder (portable): `app\build\windows\x64\runner\Release\` with `ZahiKarigarPro.exe`
- Installer: `installer\Output\ZahiKarigarPro-Setup-1.0.0.exe`

Before running `iscc`, copy `msvcp140.dll`, `vcruntime140.dll` and `vcruntime140_1.dll` from `C:\Windows\System32` of
the build PC into `installer\redist\` so the program starts on PCs without the Visual C++ runtime.

Data: `%APPDATA%\Zahi Tech\Zahi Karigar Pro\` (database, photos, logo). Backups default to `E:\ZahiKarigar Backups`
when an E: drive exists, otherwise `Documents\ZahiKarigar Backups`. Uninstalling never removes data or backups.

Code signing (optional, recommended): sign `ZahiKarigarPro.exe` and the setup file with your code-signing
certificate (`signtool sign /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 /f cert.pfx ...`) so Windows
SmartScreen warns less. A certificate costs money; it was not added.

## 5. Windows: License Generator

```powershell
cd license_generator
flutter pub get
flutter test
flutter build windows --release
& "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" /DAppVersion=1.0.0 ..\installer\license_generator.iss
```

Output: `installer\Output\ZahiLicenseGenerator-Setup-1.0.0.exe`. Install it only on Zahi Tech's own PC.
Its working folder (key, register, issued files) is `Documents\Zahi Tech License Generator`; it can be moved
with **Change** on the unlock screen. The command-line version does the same job:

```bash
cd packages/zahi_license
dart run zahi_license:zkl init --key zahi_signing.zkkey
dart run zahi_license:zkl issue --key zahi_signing.zkkey --licensee "Ali Electric" --device K7QM-2HXA-9PZT-4RBC --type annual --out ali.zkl
```

## 6. Releasing updates

1. Raise `version:` in `app/pubspec.yaml` (for example `1.1.0+2`; the `+2` is the Android version code and must always grow).
2. If the database changes, **append** a migration in `app/lib/data/schema.dart` (never edit a released one) and raise `AppDatabase.appVersion`.
3. Run `scripts/run_all_tests.sh` (includes the migration tests).
4. Build with the **same** Android keystore and the **same** `ZK_LICENSE_PUBKEYS` (add new keys, never remove keys still used by customers).
5. Windows: run the new installer over the old one; it keeps the same AppId, so it upgrades in place.

On first start after an update, the app copies the database to a safety backup before upgrading it. If the upgrade
fails, the old database stays as it was and the app shows where the copy is.

## 7. Running the tests

```bash
./scripts/run_all_tests.sh
```

Optional end-to-end licence check against a real generator file and the build-time key:

```bash
cd app
flutter test test/license_build_key_test.dart --dart-define=ZK_LICENSE_PUBKEYS=KID:BASE64 --dart-define=ZK_TEST_LICENSE_FILE=/path/file.zkl
```

Sample PDFs (English and Urdu, A4 and thermal) can be written for a visual check:
`ZK_PDF_OUT=/tmp/pdfs flutter test test/pdf_test.dart`.
