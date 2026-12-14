import Foundation

/// Enabled only for a local developer test launch. The receipt lives in the
/// app sandbox. Never persist account details, device IDs, errors or pair data.
enum OmegaSetupCheck {
    static var requested: Bool { ProcessInfo.processInfo.arguments.contains("--omega-setup-check") }

    @MainActor static var verification: String?
    @MainActor static var signingCheck: String?
    @MainActor static var lastStage = ""
    @MainActor static func record(_ step: String, connection: Bool, signedIn: Bool) {
        guard requested else { return }
        if step != "locsim-failed" { lastStage = step }
        let fm = FileManager.default
        guard let folder = try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                         appropriateFor: nil, create: true) else { return }
        let app = InstalledApp.fetchAltStore(in: DatabaseManager.shared.viewContext)
        let data: [String: Any] = [
            "lastStage": lastStage,
            "signingTest": signingCheck ?? "idle",
            "locSimExpiry": Int(InstalledApp.fetchActiveApps(in: DatabaseManager.shared.viewContext)
                .first { $0.bundleIdentifier == OmegaCatalog.locSimID }?.expirationDate.timeIntervalSince1970 ?? 0),
            "verification": verification ?? "untested", "step": step, "checkedAt": Int(Date().timeIntervalSince1970),
            "storeTracked": app != nil,
            "omegaSource": OmegaSource.installed(in: DatabaseManager.shared.viewContext),
            "autoRenew": UserDefaults.standard.isBackgroundRefreshEnabled,
            "paired": PairingFileManager.shared.hasPairingFile(),
            "liveConnection": connection,
            "signedIn": signedIn,
            "signingIdentity": OmegaSigningView.ready,
            "profileExpiry": Int(app?.expirationDate.timeIntervalSince1970 ?? 0),
            "locSimManaged": InstalledApp.fetchActiveApps(in: DatabaseManager.shared.viewContext)
                .contains { $0.bundleIdentifier == OmegaCatalog.locSimID && $0.resignedBundleIdentifier == OmegaCatalog.locSimID }
        ]
        guard let receipt = try? JSONSerialization.data(withJSONObject: data, options: [.sortedKeys]) else { return }
        var target = folder.appendingPathComponent("OmegaSetup.json")
        try? receipt.write(to: target, options: [.atomic, .completeFileProtection])
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try? target.setResourceValues(attributes)
    }
}
