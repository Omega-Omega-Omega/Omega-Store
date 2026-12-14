#!/bin/bash
# Pass the UDID of a booted disposable iPhone simulator. No physical device destinations.
set -euo pipefail
cd "$(dirname "$0")/../.."
sim="${1:?Pass the UDID of a booted iPhone simulator (iOS 17+)}"
[[ "$sim" =~ ^[0-9A-Fa-f-]{36}$ ]] && xcrun simctl list devices booted | grep -Fiq "($sim)" || {
    echo 'Choose a booted iPhone simulator by UDID.' >&2; exit 2;
}
dd="${OMEGA_DERIVED_DATA:-$PWD/build/OmegaDerivedData}"
python3 scripts/omega/catalog.py
xcodebuild -project AltStore.xcodeproj -scheme SideStore -configuration Debug \
    -destination "platform=iOS Simulator,id=$sim" -derivedDataPath "$dd" -skipPackageUpdates -jobs 3 \
    CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=XYZ0123456 ONLY_ACTIVE_ARCH=YES build
app="$dd/Build/Products/Debug-iphonesimulator/SideStore.app"
[[ "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = "com.omega.store.XYZ0123456" ]]
xcrun simctl install "$sim" "$app"
xcodebuild -project scripts/omega/UICheck/OmegaCheck.xcodeproj -scheme OmegaCheck \
    -destination "platform=iOS Simulator,id=$sim" -derivedDataPath "$dd/UITests" \
    -parallel-testing-enabled NO test
