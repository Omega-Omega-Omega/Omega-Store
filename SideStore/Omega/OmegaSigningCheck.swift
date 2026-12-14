import Foundation
import CryptoKit
import SideSign
import CodeSignKit

/// A local signing rehearsal. The inputs are fixed resources inside the signed
/// app. Never accept an external path, write to Documents, request a profile,
/// install an app, or send a signing identity outside this process.
enum OmegaSigningCheck {
    enum Result: String {
        case noIdentity, busy, staging, profile, signStore, verifyStore, signIPA, verifyIPA, store, both
        var message: String {
            switch self {
            case .both: return "Verified signatures for the Store, its widget and a test copy of the bundled IPA. No apps were installed."
            case .store: return "Verified signatures for the Store and its widget. No apps were installed."
            case .noIdentity: return "Check the Apple Account and signing certificate, then try again."
            case .busy: return "A signing check is already in progress."
            case .staging: return "Couldn’t prepare the test copy. Check available storage."
            case .profile: return "Test skipped. The embedded profiles have expired or don’t include this certificate. New installs can use fresh profiles."
            case .signStore, .verifyStore: return "Couldn’t verify a new Store signature. Check your profiles before updating."
            case .signIPA, .verifyIPA: return "The Store and widget passed. Couldn’t verify the bundled IPA with its existing profile."
            }
        }
    }

    @MainActor private static var running = false

    @MainActor static func run() async -> Result {
        guard !running else { return .busy }
        running = true
        defer { running = false }
        guard OmegaSigningView.ready,
              let team = try? await AuthManager.shared.getAuthenticatedTeam(),
              Bundle.Info.activeBundleIdentifier == OmegaRenewPolicy.base + "." + team.identifier,
              let signer = try? CertificateManager.shared.loadActiveCertificate()?.certificate,
              OmegaIdentityImport.usable(signer, teamID: team.identifier) else { return .noIdentity }
        return await Task.detached(priority: .utility) { await check(team, signer) }.value
    }

    private static func check(_ team: ALTTeam, _ signer: ALTCertificate) async -> Result {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let copy = folder.appendingPathComponent("Store.app")
        let storeID = OmegaRenewPolicy.base + "." + team.identifier
        var stage = Result.staging
        do {
            guard let der = signer.data else { return .noIdentity }
            try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.protectionKey: FileProtectionType.complete])
            defer { try? fm.removeItem(at: folder) }
            // Copy only the app, with no Loader identity or personal companion.
            // The catalog copy is staged separately for the ordinary IPA check.
            try fm.createDirectory(at: copy, withIntermediateDirectories: false)
            let skip = ["_CodeSignature", "ALTCertificate.p12", "OmegaLocSim.devicepackage", "LocSim.omegapackage"]
            for file in try fm.contentsOfDirectory(at: Bundle.main.bundleURL, includingPropertiesForKeys: nil) {
                guard !skip.contains(file.lastPathComponent) else { continue }
                try fm.copyItem(at: file, to: copy.appendingPathComponent(file.lastPathComponent))
            }
            // Some installed resources are read-only. Change only this temporary
            // copy, refusing links before touching any file permissions.
            guard let contents = fm.enumerator(at: copy, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                else { return .staging }
            for case let file as URL in contents {
                let attrs = try file.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard attrs.isSymbolicLink != true else { return .staging }
                if !fm.isWritableFile(atPath: file.path) {
                    try fm.setAttributes([.posixPermissions: attrs.isDirectory == true ? 0o700 : 0o600], ofItemAtPath: file.path)
                }
            }
            guard let store = ALTApplication(fileURL: copy), store.bundleIdentifier == storeID,
                  store.appExtensions.count == 1, store.appExtensions.first?.bundleIdentifier == storeID + ".AltWidget" else { return .staging }
            func covers(_ profile: ALTProvisioningProfile) -> Bool {
                profile.teamIdentifier == team.identifier && profile.expirationDate > Date() &&
                    profile.certificates.contains { $0.data == der }
            }
            let marker = Data(UUID().uuidString.utf8)
            var previousHashes = [String: [String]]()
            func verified(_ app: ALTApplication) -> Bool {
                guard let executable = app.executableURL,
                      let chain = try? MachOParser(url: executable).certificates(),
                      let profile = app.provisioningProfile, covers(profile),
                      OmegaIdentityRules.signer(permitted: profile.certificates.compactMap(\.data), chain: chain) == der,
                      !chain.isEmpty else { return false }
                if app.bundleIdentifier != OmegaCatalog.locSimID {
                    let resources = app.fileURL.appendingPathComponent("_CodeSignature/CodeResources")
                    guard let prior = previousHashes[app.bundleIdentifier], !prior.isEmpty,
                          let current = try? MachOParser(url: executable).getCDHashes(), !current.isEmpty, current != prior,
                          profile.bundleIdentifier == app.bundleIdentifier || profile.bundleIdentifier == storeID,
                          app.entitlements["application-identifier"] as? String == team.identifier + "." + profile.bundleIdentifier,
                          app.entitlements["com.apple.security.application-groups"] as? [String] == ["group." + storeID],
                          app.entitlements["keychain-access-groups"] == nil,
                          let bytes = try? Data(contentsOf: resources),
                          let plist = try? PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String: Any],
                          let files = plist["files2"] as? [String: Any],
                          let entry = files["OmegaCheck.txt"] as? [String: Any],
                          entry["hash2"] as? Data == Data(SHA256.hash(data: marker)) else { return false }
                }
                let result = SignatureVerifier.verify(url: app.fileURL, deep: !app.isExtension)
                return result.isValid && result.teamIdentifier == team.identifier &&
                    result.bundleIdentifier == app.bundleIdentifier
            }
            let profiles = store.allAppBundles.compactMap(\.provisioningProfile)
            guard profiles.count == 2, profiles.allSatisfy(covers),
                  profiles[0].bundleIdentifier == storeID,
                  [storeID, storeID + ".AltWidget"].contains(profiles[1].bundleIdentifier) else { return .profile }
            // A distinct sealed resource makes the new signature independent
            // of the original. Delete existing resource seals as in the installer.
            for app in store.allAppBundles {
                guard let executable = app.executableURL else { return .staging }
                previousHashes[app.bundleIdentifier] = try MachOParser(url: executable).getCDHashes()
                let seals = app.fileURL.appendingPathComponent("_CodeSignature")
                if fm.fileExists(atPath: seals.path) { try fm.removeItem(at: seals) }
                try marker.write(to: app.fileURL.appendingPathComponent("OmegaCheck.txt"))
            }
            stage = .signStore
            try await ALTSigner(team: team, certificate: signer).signApp(at: copy, provisioningProfiles: profiles, progress: nil)
            guard let signed = ALTApplication(fileURL: copy), signed.allAppBundles.count == 2,
                  signed.allAppBundles.allSatisfy(verified) else { return .verifyStore }
            try fm.removeItem(at: copy)

            // A personal package supplies a matching profile for the ordinary
            // IPA signer. Always sign the separate, hash-pinned catalog build.
            guard OmegaSignedLocSim.available, let source = OmegaSignedLocSim.resource,
                  let pin = Bundle.main.object(forInfoDictionaryKey: "OmegaLocSimDigest") as? String else { return .store }
            stage = .signIPA
            try OmegaRenewPolicy.checkDigest(of: source, expected: pin)
            let original = folder.appendingPathComponent("Profile.ipa")
            try fm.copyItem(at: source, to: original)
            let known = try fm.unzipAppBundle(at: original, toDirectory: folder)
            guard let profile = ALTApplication(fileURL: known)?.provisioningProfile,
                  profile.bundleIdentifier == OmegaCatalog.locSimID, covers(profile) else { return .store }
            let fixture = try OmegaCatalog.stage()
            defer { try? fm.removeItem(at: fixture.deletingLastPathComponent()) }
            let ipa = try fm.unzipAppBundle(at: fixture, toDirectory: fixture.deletingLastPathComponent())
            guard let app = ALTApplication(fileURL: ipa), app.bundleIdentifier == OmegaCatalog.locSimID,
                  app.appExtensions.isEmpty, app.provisioningProfile == nil else { return .signIPA }
            let target = IPAProfileSigner.Target(url: ipa, sourceID: app.bundleIdentifier, bundleID: app.bundleIdentifier,
                                                 requested: app.entitlements, profile: profile)
            try IPAProfileSigner.sign(at: ipa, targets: [target], teamID: team.identifier,
                                      certificate: signer, storeID: OmegaRenewPolicy.base)
            guard let result = ALTApplication(fileURL: ipa), verified(result) else { return .verifyIPA }
            return .both
        } catch { return stage }
    }
}
