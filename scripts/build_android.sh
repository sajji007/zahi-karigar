#!/usr/bin/env bash
# Builds Zahi Karigar Mobile for Android (APK for direct install, AAB for Play Store).
# Needs Flutter and the Android SDK (Android Studio installs it).
#
#   export ZK_LICENSE_PUBKEYS="KID:BASE64"            # License Generator > Signing key
#   export ZK_GOOGLE_SERVER_CLIENT_ID="...apps.googleusercontent.com"   # optional, see docs/GOOGLE_DRIVE_SETUP.md
#   ./scripts/build_android.sh 1.0.0 1
#
# Release signing: create app/android/key.properties (see docs/BUILD.md).
# Every update MUST be signed with the same keystore or Android refuses it.
# NOT RUN by the developer: the Android SDK could not be downloaded on the build machine.
set -euo pipefail
VERSION="${1:-1.0.0}"; BUILD="${2:-1}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${ZK_LICENSE_PUBKEYS:?Set ZK_LICENSE_PUBKEYS first (License Generator > Signing key)}"
[ -f "$ROOT/app/android/key.properties" ] || { echo "app/android/key.properties is missing: release would be signed with the debug key"; exit 1; }

DEFINES=(--dart-define=ZK_LICENSE_PUBKEYS="$ZK_LICENSE_PUBKEYS")
[ -n "${ZK_GOOGLE_SERVER_CLIENT_ID:-}" ] && DEFINES+=(--dart-define=ZK_GOOGLE_SERVER_CLIENT_ID="$ZK_GOOGLE_SERVER_CLIENT_ID")

cd "$ROOT/app"
flutter pub get
flutter test
flutter build apk --release --build-name="$VERSION" --build-number="$BUILD" "${DEFINES[@]}"
flutter build appbundle --release --build-name="$VERSION" --build-number="$BUILD" "${DEFINES[@]}"
echo "APK: app/build/app/outputs/flutter-apk/app-release.apk"
echo "AAB: app/build/app/outputs/bundle/release/app-release.aab"
