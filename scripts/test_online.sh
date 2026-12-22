#!/usr/bin/env bash
# Starts the marketplace server on this computer with an empty database and runs
# the whole online flow with the app's own code: karigar sign-up, approval,
# customer request, rate, chat, rating, cloud backup and restore.
# Nothing is put on the internet.
set -euo pipefail
cd "$(dirname "$0")/.."
DB="$(mktemp -d)/zk-e2e.db"
(cd marketplace/server && npm ci --silent)
(cd marketplace/server && exec node --disable-warning=ExperimentalWarning dev/server.mjs 8799 "$DB") &
SERVER=$!
trap 'kill $SERVER 2>/dev/null || true' EXIT
for _ in $(seq 1 30); do curl -sf http://127.0.0.1:8799/api/meta >/dev/null && break; sleep 1; done
curl -sf http://127.0.0.1:8799/api/meta >/dev/null || { echo "The server did not start"; exit 1; }
cd app
flutter pub get
ZK_E2E_URL=http://127.0.0.1:8799 flutter test test/online_e2e_test.dart
