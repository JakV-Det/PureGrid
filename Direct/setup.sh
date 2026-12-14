#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
fail() { echo "$*" >&2; exit 1; }
repo=${1:-}
[[ "$repo" =~ ^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_-][A-Za-z0-9._-]*$ ]] ||
    fail "Aufruf: bash Direct/setup.sh GITHUB-NAME/PureGrid-Releases"
source ./account.sh
version=2.11.0
# SHA-256 from the official Package.swift at the matching release tag.
checksum=f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15
if [[ ! -d Vendor ]]; then
    tmp=$(mktemp -d "$PWD/.setup.XXXXXXXX")
    trap 'rm -rf "$tmp"' EXIT
    curl -fLSs --proto '=https' --proto-redir '=https' --retry 2 \
        "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-for-Swift-Package-Manager.zip" -o "$tmp/Sparkle.zip"
    echo "$checksum  $tmp/Sparkle.zip" | shasum -a 256 -c -
    ditto -x -k "$tmp/Sparkle.zip" "$tmp/sdk"
    framework=$(find "$tmp/sdk" -type d -path '*/macos-*/Sparkle.framework' -print -quit)
    keys=$(find "$tmp/sdk" -name generate_keys -type f -print -quit)
    [[ -n "$framework" && -x "$keys" ]] || fail "Sparkle-Archiv ist unvollständig."
    mkdir "$tmp/Vendor"
    ditto "$framework" "$tmp/Vendor/Sparkle.framework"
    ditto "$(dirname "$keys")" "$tmp/Vendor/bin"
    [[ -x "$tmp/Vendor/bin/generate_appcast" ]] || fail "generate_appcast fehlt."
    echo "$version" > "$tmp/Vendor/version"
    mv "$tmp/Vendor" Vendor
fi
[[ "$(cat Vendor/version)" == "$version" ]] || fail "Unerwartete Sparkle-Version in Direct/Vendor."
if [[ ! -f Updates.xcconfig ]]; then
    Vendor/bin/generate_keys --account "$account"
fi
key=$(Vendor/bin/generate_keys --account "$account" -p) ||
    fail "Vorhandenen Signaturschlüssel aus der Sicherung wiederherstellen."
[[ "$key" =~ ^[A-Za-z0-9+/]{43}=$ ]] || fail "Ungültiger öffentlicher Schlüssel."
# Encode slashes so a pair in the Base64 value cannot start an xcconfig comment.
encoded=$(printf '%s' "$key" | sed 's@/@$(PG_SLASH)@g')
if [[ -f Updates.xcconfig ]]; then
    grep -Fxq "SPARKLE_PUBLIC_KEY = $encoded" Updates.xcconfig ||
        fail "Schlüssel weicht ab. Keine bestehende Konfiguration überschrieben."
    grep -Fxq "SPARKLE_REPOSITORY = $repo" Updates.xcconfig ||
        fail "Das konfigurierte Release-Repository weicht ab. Bestehende Feed-URL prüfen."
else
    printf 'SPARKLE_REPOSITORY = %s\nSPARKLE_PUBLIC_KEY = %s\n' "$repo" "$encoded" > Updates.xcconfig
fi
echo "Fertig. Xcode öffnen und das Scheme PureGrid Direct wählen."
