# Sourced by setup.sh and release.sh from the Direct directory.
[[ -f ../Signing.local.xcconfig ]] ||
    fail "Lege Signing.local.xcconfig im Projektordner an. Vorlage siehe Signing.xcconfig."
base_id=$(sed -nE 's/^[[:space:]]*PUREGRID_BUNDLE_ID[[:space:]]*=[[:space:]]*([A-Za-z0-9.-]+)[[:space:]]*$/\1/p' ../Signing.local.xcconfig)
[[ "$base_id" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ && "$base_id" != org.example.PureGrid ]] ||
    fail "Eigene PUREGRID_BUNDLE_ID in Signing.local.xcconfig eintragen."
account="$base_id.direct"
