#!/bin/bash
set -euo pipefail
fail() { echo "$*" >&2; exit 1; }
[[ $# == 1 && -d "$1/Contents" ]] || fail "Aufruf: bash Direct/release.sh /Pfad/zu/PureGrid.app"
app=$(cd "$1" && pwd)
cd "$(dirname "$0")"
[[ -x Vendor/bin/generate_appcast && -f Updates.xcconfig ]] || fail "Zuerst Direct/setup.sh ausführen."
read_info() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Contents/Info.plist"; }
repo=$(sed -n 's/^SPARKLE_REPOSITORY = //p' Updates.xcconfig)
source ./account.sh
[[ "$(basename "$app")" == PureGrid.app && "$(read_info CFBundleIdentifier)" == "$account" ]] ||
    fail "Bitte die exportierte PureGrid.app aus PureGrid Direct auswählen."
[[ "$(read_info SUFeedURL)" == "https://github.com/$repo/releases/latest/download/appcast.xml" ]] ||
    fail "Feed-Adresse stimmt nicht mit Updates.xcconfig überein."
[[ "$(read_info SUPublicEDKey)" == "$(Vendor/bin/generate_keys --account "$account" -p)" ]] ||
    fail "Der Sparkle-Schlüssel passt nicht zur App."
for setting in SURequireSignedFeed SURequireFeedBundleIdentifier SUVerifyUpdateBeforeExtraction SUEnableInstallerLauncherService SUEnableDownloaderService; do
    [[ "$(read_info "$setting")" == true ]] || fail "$setting fehlt."
done
build=$(read_info CFBundleVersion)
[[ "$build" =~ ^[1-9][0-9]*$ ]] || fail "Bitte eine positive ganzzahlige Buildnummer verwenden."
codesign --verify --deep --strict --verbose=2 "$app"
codesign -dv "$app" 2>&1 | grep '^Authority=Developer ID Application:' || fail "Developer-ID-Signatur fehlt."
xcrun stapler validate "$app"
spctl --assess --type execute --verbose "$app"
tag="build-$build"
mkdir -p Releases
[[ ! -e "Releases/$tag" ]] || fail "Build bereits vorbereitet. Vorhandene Dateien bleiben unverändert."
tmp=$(mktemp -d "$PWD/Releases/.prepare.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
archive="PureGrid-$build.zip"
prefix="https://github.com/$repo/releases/download/$tag/"
ditto -c -k --sequesterRsrc --keepParent "$app" "$tmp/$archive"
Vendor/bin/generate_appcast --account "$account" --download-url-prefix "$prefix" "$tmp"
feed="$tmp/appcast.xml"
xmllint --noout "$feed"
grep -Fq "$prefix$archive" "$feed" || fail "Download-URL im Feed prüfen."
grep -Fq 'sparkle:edSignature=' "$feed" || fail "Signatur fehlt."
grep -Fq "$account" "$feed" || fail "Bundle-ID im Feed fehlt."
mv "$tmp" "Releases/$tag"
echo "GitHub-Release als Latest veröffentlichen: https://github.com/$repo/releases/new"
echo "Tag: $tag"
echo "Beide Dateien hochladen: $PWD/Releases/$tag/{appcast.xml,$archive}"
