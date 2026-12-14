#!/bin/bash
# Requires the checked-out Debug build installed on a disposable simulator
# with a lower CURRENT_PROJECT_VERSION. Only ever review and cancel.
set -euo pipefail
cd "$(dirname "$0")/../.."
sim="${1:?Booted simulator UUID required}"
ipa="${2:?Newer Omega Store IPA with matching .sha256 required}"
[[ "$sim" =~ ^[0-9A-Fa-f-]{36}$ ]] && xcrun simctl list devices booted | grep -Fqi "($sim)" || exit 2
test -f "$ipa" && test -f "$ipa.sha256" || exit 3
[[ "$(shasum -a 256 "$ipa" | cut -d' ' -f1)" == "$(awk 'NR==1 {print $1}' "$ipa.sha256")" ]] || exit 4
dd="${OMEGA_DERIVED_DATA:-$PWD/build/OmegaDerivedData}"
data="$(xcrun simctl get_app_container "$sim" com.omega.store.XYZ0123456 data)"
[[ -d "$data/Library/Caches" ]] || exit 5
copy="$data/Library/Caches/OmegaQAUpdate.ipa"
[[ ! -e "$copy" && ! -e "$copy.sha256" ]] || exit 6
trap 'rm -f "$copy" "$copy.sha256"' EXIT
cp "$ipa" "$copy"
cp "$ipa.sha256" "$copy.sha256"
xcodebuild -project scripts/omega/UICheck/OmegaCheck.xcodeproj -scheme OmegaCheck \
    -destination "platform=iOS Simulator,id=$sim" -derivedDataPath "$dd/UITests-update" \
    -parallel-testing-enabled NO -only-testing:OmegaCheck/OmegaCheck/testLocalUpdateReview \
    'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) DEBUG OMEGA_UPDATE_REVIEW' test
