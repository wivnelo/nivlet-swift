#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
configuration=${1:-Debug}
version=$(cat "$root/VERSION")
build_number=${NIVLET_BUILD_NUMBER:-1}
case "$configuration" in
    Release) bundle_id=dev.local.DesktopToolkit; set -- -Osize ;;
    Debug) bundle_id=dev.local.DesktopToolkit.dev; set -- -Onone -D DEBUG ;;
    *) echo "Usage: build.sh [Debug|Release]" >&2; exit 1 ;;
esac
app="$root/build/$configuration/Nivlet.app"
contents="$app/Contents"
rm -rf "$app"
mkdir -p "$contents/MacOS" "$contents/Resources" "$contents/Frameworks"

xcrun swiftc "$@" -swift-version 5 -warnings-as-errors -target arm64-apple-macos13.0 \
    -module-cache-path "$root/build/ModuleCache" -Xlinker -dead_strip \
    -Xlinker -weak_framework -Xlinker Translation -Xlinker -weak_framework -Xlinker _Translation_SwiftUI \
    "$root"/Sources/Core/*.swift "$root"/Sources/App/*.swift "$root"/Sources/App/*/*.swift "$root"/Sources/Capture/*.swift \
    -o "$contents/MacOS/Nivlet"

sed -e "s/__BUNDLE_ID__/$bundle_id/" -e "s/__VERSION__/$version/" -e "s/__BUILD__/$build_number/" \
    "$root/Resources/Info.plist" > "$contents/Info.plist"
cp "$root/Resources/settings.html" "$contents/Resources/"
cp -R "$root/Resources/localizations" "$root/Resources/assets" "$contents/Resources/"
cp "$root/LICENSE" "$root/Resources/THIRD-PARTY-NOTICES.md" "$contents/Resources/"

iconset="$root/build/AppIcon.iconset"
rm -rf "$iconset" && mkdir -p "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$root/Resources/assets/nivlet-icon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$root/Resources/assets/nivlet-icon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$contents/Resources/AppIcon.icns"
rm -rf "$iconset" "$contents/Resources/assets/nivlet-icon.png"
sips -z 160 160 "$root/Resources/assets/nivlet-icon.png" --out "$contents/Resources/assets/nivlet-icon.png" >/dev/null

if [ "$configuration" = Release ]; then
    sh "$root/scripts/fetch-sparkle.sh"
    ditto "$root/vendor/sparkle-2.10.0/Sparkle.framework" "$contents/Frameworks/Sparkle.framework"
    printf '\n## Sparkle 2.10.0\n\n' >> "$contents/Resources/THIRD-PARTY-NOTICES.md"
    cat "$root/vendor/sparkle-2.10.0/LICENSE" >> "$contents/Resources/THIRD-PARTY-NOTICES.md"
    strip -rSTx "$contents/MacOS/Nivlet"
    codesign --force --sign - --entitlements "$root/Resources/Nivlet.entitlements" "$app"
else
    codesign --force --sign - "$app"
fi
codesign --verify --deep --strict "$app"
echo "$app"
