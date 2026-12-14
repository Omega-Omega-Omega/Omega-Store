#!/bin/bash
# Create a sideloadable arm64 IPA without accessing Xcode accounts or devices.
set -euo pipefail
cd "$(dirname "$0")/../.."
root="$PWD"
dd="${OMEGA_DERIVED_DATA:-$root/build/OmegaDerivedData}"
ipa="${OMEGA_IPA:-$root/build/Omega-Store.ipa}"
[[ "$dd" = /* && "$ipa" = /* && "$ipa" = *.ipa ]] || { echo 'Use absolute build paths.' >&2; exit 1; }
mkdir -p "$(dirname "$ipa")"
python3 scripts/omega/catalog.py "$@"
xcodebuild -project AltStore.xcodeproj -scheme SideStore -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$dd" -skipPackageUpdates -jobs 8 \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM=XYZ0123456 ONLY_ACTIVE_ARCH=YES build
stage="$(mktemp -d "${TMPDIR:-/tmp}/omega-ipa.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Payload/OmegaStore.app"
mkdir "$stage/Payload" "$stage/helper"
ditto --norsrc --noextattr "$dd/Build/Products/Release-iphoneos/SideStore.app" "$app"
# Fake signatures carry app group metadata into iLoader and other signers.
# They aren't development or distribution signatures.
sign() {
  codesign --force --sign - --timestamp=none --generate-entitlement-der --entitlements "$1" "$2"
  codesign --verify --strict "$2"
}
cd "$stage/helper"
unzip -oq "$app/SideBackup.ipa"
sed 's/$(APP_GROUP_IDENTIFIER)/com.omega.store/g' "$root/SideBackup/SideBackup.entitlements" > "$stage/backup.plist"
sign "$stage/backup.plist" Payload/SideBackup.app
zip -Xqry "$stage/SideBackup.ipa" Payload
mv "$stage/SideBackup.ipa" "$app"
cd "$stage"
shopt -s nullglob
for framework in "$app/Frameworks/"*.framework; do codesign --force --sign - --timestamp=none "$framework"; done
sign "$root/AltWidget/Resources/ReleaseEntitlements.plist" "$app/PlugIns/AltWidgetExtension.appex"
sign "$root/AltStore/Resources/ReleaseEntitlements.plist" "$app"
codesign --verify --deep --strict "$app"
zip -Xqry -6 Omega-Store.ipa Payload
python3 "$root/scripts/omega/verify_package.py" "$stage/Omega-Store.ipa"
mv "$stage/Omega-Store.ipa" "$ipa"
cd "$(dirname "$ipa")"
shasum -a 256 "$(basename "$ipa")" > "$ipa.sha256"
cat "$ipa.sha256"
