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
mkdir -p "$contents/MacOS" "$contents/Helpers" "$contents/Resources" "$contents/Frameworks"

compile() {
    xcrun swiftc "$@" -swift-version 5 -warnings-as-errors -target arm64-apple-macos13.0 \
        -module-cache-path "$root/build/ModuleCache" -Xlinker -dead_strip
}
compile "$@" "$root"/Sources/Core/*.swift "$root"/Sources/App/*.swift "$root"/Sources/App/*/*.swift -o "$contents/MacOS/Nivlet"
compile "$@" -Xlinker -weak_framework -Xlinker Translation -Xlinker -weak_framework -Xlinker _Translation_SwiftUI \
    "$root"/Sources/Capture/*.swift -o "$contents/Helpers/capture-helper"

sed -e "s/__BUNDLE_ID__/$bundle_id/" -e "s/__VERSION__/$version/" -e "s/__BUILD__/$build_number/" \
    "$root/Resources/Info.plist" > "$contents/Info.plist"
cp "$root/Resources/settings.html" "$contents/Resources/"
cp -R "$root/Resources/localizations" "$root/Resources/assets" "$contents/Resources/"
cp "$root/LICENSE" "$root/Resources/THIRD-PARTY-NOTICES.md" "$contents/Resources/"

catalog="$root/build/Icon.xcassets"
iconset="$catalog/AppIcon.appiconset"
rm -rf "$catalog" && mkdir -p "$iconset" "$root/build/icon"
images=""
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        sips -z $((size * scale)) $((size * scale)) "$root/Resources/assets/nivlet-icon.png" --out "$iconset/icon_${size}@${scale}x.png" >/dev/null
        images="$images{\"filename\":\"icon_${size}@${scale}x.png\",\"idiom\":\"mac\",\"scale\":\"${scale}x\",\"size\":\"${size}x${size}\"},"
    done
done
printf '{"images":[%s],"info":{"author":"xcode","version":1}}' "${images%,}" > "$iconset/Contents.json"
printf '{"info":{"author":"xcode","version":1}}' > "$catalog/Contents.json"
xcrun actool "$catalog" --compile "$root/build/icon" --platform macosx --minimum-deployment-target 13.0 \
    --app-icon AppIcon --output-partial-info-plist "$root/build/icon/partial.plist" >/dev/null
cp "$root/build/icon/AppIcon.icns" "$contents/Resources/AppIcon.icns"
rm -rf "$catalog" "$root/build/icon" "$contents/Resources/assets/nivlet-icon.png"
sips -z 160 160 "$root/Resources/assets/nivlet-icon.png" --out "$contents/Resources/assets/nivlet-icon.png" >/dev/null

if [ "$configuration" = Release ]; then
    sh "$root/scripts/fetch-sparkle.sh"
    ditto --arch arm64 "$root/vendor/sparkle-2.10.0/Sparkle.framework" "$contents/Frameworks/Sparkle.framework"
    for part in Headers PrivateHeaders Modules; do
        rm -rf "$contents/Frameworks/Sparkle.framework/$part" "$contents/Frameworks/Sparkle.framework/Versions/B/$part"
    done
    printf '\n## Sparkle 2.10.0\n\n' >> "$contents/Resources/THIRD-PARTY-NOTICES.md"
    cat "$root/vendor/sparkle-2.10.0/LICENSE" >> "$contents/Resources/THIRD-PARTY-NOTICES.md"
    strip -rSTx "$contents/MacOS/Nivlet" "$contents/Helpers/capture-helper"
fi
sh "$root/scripts/sign.sh" "$app"
echo "$app"
