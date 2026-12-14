// Validate the actual signed targets. A provisioning profile may allow more
// groups than the IPA requested, particularly after a backup or manual override.
struct StoreSigningPolicy {
    let storeID: String

    enum Purpose {
        case install, storeMaintenance, backupHelper
    }

    func allows(bundleID: String, entitlements: [String: any Sendable], purpose: Purpose) -> Bool {
        guard let appID = entitlements["application-identifier"] as? String,
              let signedID = withoutTeam(appID) else { return false }
        let base = storeID.lowercased()
        func reserved(_ value: String, _ root: String) -> Bool {
            value.lowercased() == root || value.lowercased().hasPrefix(root + ".")
        }
        if purpose == .storeMaintenance {
            // The widget can reuse the main app profile.
            return reserved(bundleID, base) && reserved(signedID, base)
        }
        guard !reserved(bundleID, base), !reserved(signedID, base) else { return false }

        if let access = entitlements["keychain-access-groups"] {
            guard let groups = access as? [String] else { return false }
            for group in groups {
                guard let name = withoutTeam(group) else { return false }
                if reserved(name, base) || reserved(name, "group." + base) { return false }
                if name.hasSuffix("*") {
                    let prefix = name.dropLast().lowercased()
                    if (base + ".").hasPrefix(prefix) || ("group." + base + ".").hasPrefix(prefix) {
                        return false
                    }
                }
            }
        }
        if purpose != .backupHelper, let access = entitlements["com.apple.security.application-groups"] {
            guard let groups = access as? [String] else { return false }
            if groups.contains(where: { reserved($0, "group." + base) }) { return false }
        }
        return true
    }

    private func withoutTeam(_ value: String) -> String? {
        let parts = value.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return String(parts[1])
    }
}
