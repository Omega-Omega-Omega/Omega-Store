#!/bin/bash
# Offline macOS test. Uses disposable, synthetic records with no device data.
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/omega-tests.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
common="Dependencies/minimuxer/Common"
xcrun swiftc -module-name MinimuxerCommon -emit-module -emit-library \
  "$common"/{ConcurrencyUtils,MinimuxerConstants,PairingProtocol,PairingFile}.swift \
  -emit-module-path "$tmp/MinimuxerCommon.swiftmodule" -o "$tmp/libMinimuxerCommon.dylib"
xcrun swiftc -I "$tmp" -L "$tmp" -lMinimuxerCommon \
  SideStore/Core/Pairing/PairingHandoff.swift SideStore/Core/Operations/StoreSigningPolicy.swift \
  SideStore/Utils/common/AppBundleFingerprint.swift \
  scripts/omega/TestHandoff.swift \
  -Xlinker -rpath -Xlinker "$tmp" -o "$tmp/test"
"$tmp/test" "$tmp"
xcrun swiftc SideStore/Core/Operations/LocSimIdentity.swift scripts/omega/TestLocSimIdentity.swift -o "$tmp/locsim"
"$tmp/locsim"
xcrun swiftc SideStore/Core/Operations/StoreProfileRenewal.swift scripts/omega/TestStoreProfileRenewal.swift -o "$tmp/store"
"$tmp/store"
xcrun swiftc SideStore/Omega/OmegaRenewPolicy.swift scripts/omega/TestRenewal.swift -o "$tmp/renewal"
"$tmp/renewal" "$tmp"
xcrun swiftc SideStore/Core/Operations/IPAEntitlementPolicy.swift scripts/omega/TestIPAEntitlements.swift -o "$tmp/entitlements"
"$tmp/entitlements"
