#!/usr/bin/env bash
# Runs every automated test in the repository.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
(cd "$ROOT/packages/zahi_license" && dart pub get && dart test)
(cd "$ROOT/app" && flutter pub get && flutter analyze --no-fatal-infos && flutter test)
(cd "$ROOT/license_generator" && flutter pub get && flutter analyze --no-fatal-infos && flutter test)
