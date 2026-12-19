#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
app=$1
identity=${2:--}
if [ "$identity" = - ]; then timestamp=--timestamp=none; else timestamp=--timestamp; fi
sign() { codesign --force --sign "$identity" --options runtime "$timestamp" "$@"; }
sparkle="$app/Contents/Frameworks/Sparkle.framework"
if [ -d "$sparkle" ]; then
    sign "$sparkle/Versions/B/XPCServices/Installer.xpc"
    sign --preserve-metadata=entitlements "$sparkle/Versions/B/XPCServices/Downloader.xpc"
    sign "$sparkle/Versions/B/Autoupdate"
    sign "$sparkle/Versions/B/Updater.app"
    sign "$sparkle"
fi
sign "$app/Contents/Helpers/capture-helper"
sign --entitlements "$root/Resources/Nivlet.entitlements" "$app"
codesign --verify --deep --strict "$app"
