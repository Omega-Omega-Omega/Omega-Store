#!/bin/bash
# Compile the actual typed portal error and recovery decision, without UI or Apple ID access.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
{
    echo 'import Foundation'
    echo 'enum Constants { static let defaultAccountRepairMessage = "Test" }'
    sed -n '/^public enum DeveloperPortalError:/,/^}/p' Dependencies/SideSign/Sources/Models/Errors.swift
    sed -n '/^enum OmegaSigningReason:/,/^}/p' SideStore/Omega/OmegaSigningRecovery.swift
    cat <<'SWIFT'
typealias Reason = OmegaSigningReason
let limit = DeveloperPortalError.tooManyCertificates(cause: "pending certificate request")
precondition(Reason.recovery(for: limit) == .limit)
precondition(Reason.recovery(for: Reason.existing) == .existing)
precondition(Reason.recovery(for: DeveloperPortalError.unknown(cause: limit.localizedDescription)) == nil)
precondition(Reason.recovery(for: DeveloperPortalError.maximumAppIDLimitReached(cause: "")) == nil)
precondition(Reason.recovery(for: DeveloperPortalError.tooManyAttempts(cause: "")) == nil)
precondition(Reason.recovery(for: CancellationError()) == nil)
for free in [true, false] {
    for hasCert in [true, false] {
        precondition(Reason.preferExisting(personal: free, hasDevelopmentCertificate: hasCert, installedSignerListed: true))
        precondition(Reason.preferExisting(personal: free, hasDevelopmentCertificate: hasCert, installedSignerListed: false) == (free && hasCert))
    }
}
print("14 certificate recovery checks passed")
SWIFT
} > "$dir/main.swift"
xcrun swift "$dir/main.swift"
