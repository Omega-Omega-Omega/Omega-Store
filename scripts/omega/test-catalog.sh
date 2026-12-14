#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/omega-catalog.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
cp SideStore/Omega/LocSim.edition "$tmp/"
xcrun swiftc SideStore/Omega/{OmegaCatalog,OmegaLinks}.swift scripts/omega/TestCatalog.swift -o "$tmp/test"
"$tmp/test" missing
printf 'invalid' > "$tmp/LocSim.omegapackage"
"$tmp/test" corrupt
cp SideStore/Omega/LocSim.omegapackage "$tmp/"
"$tmp/test" "$PWD/SideStore/Omega/LocSim.omegapackage"
