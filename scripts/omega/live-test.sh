#!/bin/bash
# Run without a device or account against SideSign's actual archive implementation.
set -euo pipefail
cd "$(dirname "$0")/../.."
checkout="${OMEGA_DERIVED_DATA:-"$PWD/build/OmegaDerivedData"}/SourcePackages/checkouts/libdeflate"
[[ -f "$checkout/include/libdeflate.h" ]] || { echo "Point OMEGA_DERIVED_DATA at the checkout with resolved packages." >&2; exit 1; }
checkout="$(cd "$checkout" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/omega-live.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/ios"
cat > "$tmp/module.modulemap" <<EOF
module libdeflate { header "$checkout/include/libdeflate.h" export * }
EOF
cat > "$tmp/Log.swift" <<'EOF'
func verboseLog(_ line: String) {}
func debugLog(_ line: String) {}
EOF
archive=Dependencies/SideSign/Sources/Archiver/Archive.swift
xcrun swiftc -module-name SideSign -emit-module -emit-module-path "$tmp/SideSign.swiftmodule" -I "$tmp" \
    "$archive" "$tmp/Log.swift" -emit-object -whole-module-optimization -o "$tmp/SideSign.o"
for c in "$checkout"/lib/*.c "$checkout"/lib/arm/*.c "$checkout"/lib/x86/*.c; do
    obj="$(basename "$(dirname "$c")")-$(basename "$c").o"
    xcrun clang -O1 -I "$checkout" -I "$checkout/lib" -c "$c" -o "$tmp/$obj"
done
xcrun swiftc -I "$tmp" SideStore/Omega/OmegaLivePackage.swift SideStore/Omega/OmegaLiveShortcuts.swift scripts/omega/live-test.swift "$tmp"/*.o -o "$tmp/suite"
"$tmp/suite" "$tmp" "$@"
xcrun swiftc -I "$tmp" SideStore/Omega/OmegaLivePackage.swift SideStore/Omega/OmegaLiveShortcuts.swift scripts/omega/TestLiveSlots.swift "$tmp"/*.o -o "$tmp/slots"
"$tmp/slots"
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
ios=(-target arm64-apple-ios15.0 -sdk "$sdk")
xcrun swiftc "${ios[@]}" -module-name SideSign -emit-module -emit-module-path "$tmp/ios/SideSign.swiftmodule" -I "$tmp" \
    "$archive" "$tmp/Log.swift"
xcrun swiftc "${ios[@]}" -I "$tmp/ios" -I "$tmp" -typecheck -swift-version 5 SideStore/Omega/OmegaLive*.swift
echo "LiveContainer UI and import logic typechecked on the iOS 15 deployment target."
