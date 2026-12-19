#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
language=${1:-zh-Hans}
theme=${2:-light}
app=$(sh "$root/scripts/build.sh" Debug | tail -1)
fixture="$root/build/ui-fixture-$language-$theme.json"
node "$root/scripts/ui-fixture.cjs" "$language" "$theme" "$fixture"
"$app/Contents/MacOS/Nivlet" --settings-ui-tests "$fixture" "$root/Tests/settings-ui"
