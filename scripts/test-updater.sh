#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
sh "$root/scripts/fetch-sparkle.sh"
app="$root/build/UpdaterTest.app"
contents="$app/Contents"
rm -rf "$app"
mkdir -p "$contents/MacOS" "$contents/Frameworks"
ditto "$root/vendor/sparkle-2.10.0/Sparkle.framework" "$contents/Frameworks/Sparkle.framework"
sed -e "s/__BUNDLE_ID__/dev.local.DesktopToolkit.updater-test/" -e "s/__VERSION__/0.0.0/" -e "s/__BUILD__/1/" \
    -e "s|https://wivnelo.github.io/Nivlet/appcast.xml|https://127.0.0.1:9/appcast.xml|" \
    "$root/Resources/Info.plist" > "$contents/Info.plist"
# Not a browser: keep the test app out of the default browser list.
/usr/libexec/PlistBuddy -c "Delete :CFBundleURLTypes" -c "Delete :CFBundleDocumentTypes" "$contents/Info.plist"
xcrun swiftc -Onone -swift-version 5 -warnings-as-errors -target arm64-apple-macos13.0 \
    -module-cache-path "$root/build/ModuleCache" \
    "$root"/Sources/Core/*.swift "$root/Sources/App/Platform/Updater.swift" "$root/Tests/updater/main.swift" -o "$contents/MacOS/Nivlet"
codesign --force --sign - "$app"
"$contents/MacOS/Nivlet"
