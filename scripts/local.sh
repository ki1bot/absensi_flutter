#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export GCLOUD_PROJECT=demo-absensi
export FIRESTORE_EMULATOR_HOST=127.0.0.1:8080
export FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099

if [[ -z "${FIREBASE_EMULATOR_HUB:-}" ]]; then
  [[ -x rules-test/node_modules/.bin/firebase ]] || npm --prefix rules-test ci
  [[ -d functions/node_modules/firebase-admin ]] || npm --prefix functions ci
  mode="${1:-demo}"
  case "$mode" in demo|test|load|server) ;; *) echo 'Pilih demo, test, load atau server.' >&2; exit 2;; esac
  exec rules-test/node_modules/.bin/firebase emulators:exec --only auth,firestore --project demo-absensi "bash scripts/local.sh $mode"
fi

case "$1" in
  test)
    npm --prefix functions test
    node rules-test/pilot.mjs
    ;;
  load) node functions/test/load.js ;;
  server) exec node functions/test/local.js --seed ;;
  demo)
    node functions/test/local.js --seed &
    backend=$!
    trap 'kill "$backend" 2>/dev/null || true' EXIT
    flutter run -d "${ANDROID_SERIAL:-emulator-5554}" --flavor local
    ;;
esac
