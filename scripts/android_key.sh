#!/usr/bin/env bash
# Puts Zahi Tech's Android signing key in place for a build.
# ZK_ANDROID_KEY is "password:base64 of the PKCS12 key file". Never print it or commit it.
set -euo pipefail
cd "$(dirname "$0")/../app/android"
if [ -z "${ZK_ANDROID_KEY:-}" ]; then
  echo "::warning::ZK_ANDROID_KEY is not set: this APK gets a one-time test key and cannot update an installed app."
  exit 0
fi
KEY="$(printf '%s' "$ZK_ANDROID_KEY" | tr -d '[:space:]')"
PASS="${KEY%%:*}"
[ -n "${GITHUB_ACTIONS:-}" ] && echo "::add-mask::$PASS"
printf '%s' "${KEY#*:}" | base64 -d > app/zahi.p12
keytool -list -keystore app/zahi.p12 -storepass "$PASS" -alias zahi > /dev/null || { echo "::error::ZK_ANDROID_KEY is not complete. Copy the whole line again."; exit 1; }
printf 'storeFile=zahi.p12\nstorePassword=%s\nkeyAlias=zahi\nkeyPassword=%s\n' "$PASS" "$PASS" > key.properties
echo "Using Zahi Tech's signing key."
