#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$root/build"
xcrun swiftc -Onone -swift-version 5 -warnings-as-errors -target arm64-apple-macos13.0 \
    -module-cache-path "$root/build/ModuleCache" \
    "$root"/Sources/Core/*.swift "$root/Sources/Capture/TranslationPlan.swift" "$root"/Tests/*.swift -o "$root/build/core-tests"
"$root/build/core-tests" "$root/Resources" "$root/examples/configuration.json"
