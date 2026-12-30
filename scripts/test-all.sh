#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"
failed=0
log="${TMPDIR:-/tmp}/nivlet-test.log"
run() { if "$@" >"$log" 2>&1; then echo "PASS $*"; else echo "FAIL $*"; tail -20 "$log"; failed=1; fi; }
run sh scripts/test.sh
for test_file in Tests/settings-js/*.js; do run node "$test_file"; done
run sh scripts/test-settings-ui.sh
run python3 Tests/app/app_runtime.py build/Debug/Nivlet.app
run sh scripts/test-updater.sh
run python3 Tests/app/capture_recognition.py build/Debug/Nivlet.app/Contents/Helpers/capture-helper
run python3 -I scripts/check-privacy.py --repo .
exit "$failed"
