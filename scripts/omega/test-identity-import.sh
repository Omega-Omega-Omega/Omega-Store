#!/bin/bash
# Exercise only the production validation rules. No app, portal, PKCS#12
# import, persistent Keychain entries or user certificates are involved.
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/omega-identity.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
{
  printf 'import Foundation\nimport Security\n'
  sed -n '/^enum OmegaIdentityRules {$/,$p' SideStore/Omega/OmegaIdentityImport.swift
} > "$tmp/Rules.swift"
xcrun swiftc "$tmp/Rules.swift" scripts/omega/TestIdentityImport.swift -o "$tmp/check"
"$tmp/check"
