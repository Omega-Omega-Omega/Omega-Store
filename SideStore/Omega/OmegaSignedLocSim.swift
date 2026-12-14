import Foundation
import CoreData
import SideSign
import CryptoKit

/// An optional existing, Apple-signed LocSim release for the same personal
/// team. Its digest and bytes are both sealed in the installed Store. Neither
/// the standard IPA nor its local catalog contains a personal profile.
enum OmegaSignedLocSim {
    static var resource: URL? {
        Bundle.main.url(forResource: "OmegaLocSim", withExtension: "devicepackage")
    }
    static var available: Bool {
        resource != nil && OmegaCatalog.personal &&
        Bundle.main.object(forInfoDictionaryKey: "OmegaLocSimDigest") is String
    }

    @MainActor static func report(_ step: String, live: Bool = true) {
        OmegaSetupCheck.record(step, connection: live, signedIn: AuthManager.shared.isAuthenticated)
    }

    static func install() async throws -> Date {
        #if targetEnvironment(simulator)
        throw LocSimIdentity.Failure.package
        #else
        guard available, let url = resource,
              let digest = Bundle.main.object(forInfoDictionaryKey: "OmegaLocSimDigest") as? String,
              AuthManager.shared.isAuthenticated else { throw LocSimIdentity.Failure.package }
        await report("locsim-connection", live: false)
        try await ensureMinimuxerReady()
        let device = try await fetchUDID(forceLive: true)
        let team = try await AuthManager.shared.getAuthenticatedTeam()
        let store = try ALTProvisioningProfile(fileURL: Bundle.main.provisioningProfileURL)
        let id = LocSimIdentity.bundleID
        guard !device.isEmpty, store.teamIdentifier == team.identifier,
              Bundle.Info.activeBundleIdentifier == "com.omega.store." + team.identifier
        else { throw LocSimIdentity.Failure.team }
        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        let records = try await context.perform {
            try context.fetch(InstalledApp.fetchRequest()).map {
                LocSimIdentity.Record(original: $0.bundleIdentifier, signed: $0.resignedBundleIdentifier,
                                      custom: $0.customBundleIdentifier, team: $0.team?.identifier)
            }
        }
        let identity = try LocSimIdentity(team: team.identifier, storeTeam: store.teamIdentifier, records: records)
        await report("locsim-package")
        let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        guard SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == digest
        else { throw LocSimIdentity.Failure.package }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let ipa = dir.appendingPathComponent("OmegaLocSim.ipa")
        try fm.copyItem(at: url, to: ipa)
        let appURL = try fm.unzipAppBundle(at: ipa, toDirectory: dir)
        guard let app = ALTApplication(fileURL: appURL),
              app.version == OmegaCatalog.version, app.buildVersion == "13",
              let profile = app.provisioningProfile else { throw LocSimIdentity.Failure.package }
        try identity.checkTarget(app.bundleIdentifier, requestedID: id, hasExtensions: !app.appExtensions.isEmpty)
        try identity.checkSignature(id: app.bundleIdentifier, entitlements: app.entitlements)
        await report("locsim-signer")
        guard let signer = app.storeSigningCertificate, signer.expiryDate > Date(),
              let der = signer.data, !der.isEmpty else { throw LocSimIdentity.Failure.certificate }
        func check(_ candidate: ALTProvisioningProfile) throws {
            guard candidate.deviceIDs.contains(where: { $0.caseInsensitiveCompare(device) == .orderedSame }),
                  candidate.certificates.contains(where: { $0.data == der }) else { throw LocSimIdentity.Failure.profile }
            try identity.checkProfile(id: candidate.bundleIdentifier, team: candidate.teamIdentifier,
                                      applicationID: candidate.entitlements[.applicationIdentifier] as? String,
                                      expires: candidate.expirationDate, signingSerial: signer.serialNumber,
                                      permittedSerials: candidate.certificates.map(\.serialNumber))
        }
        try check(profile)
        // Confirm a fresh profile can authorize this exact signature before
        // asking iOS to replace the existing installation.
        await report("locsim-profile")
        let portal = DeveloperPortalProxy.shared
        let registered: ALTAppID
        let identifiers = try await portal.fetchAppIDs(for: team)
        if let match = identifiers.first(where: { $0.bundleIdentifier.caseInsensitiveCompare(id) == .orderedSame }) {
            registered = match
        } else {
            // Personal-team App IDs may lapse before the embedded profile.
            await report("locsim-register")
            registered = try await portal.addAppID(name: "Omega LocSim", bundleIdentifier: id, team: team)
        }
        guard registered.bundleIdentifier == id else { throw LocSimIdentity.Failure.conflict }
        await report("locsim-download")
        let renewed = try await portal.downloadProvisioningProfile(for: registered, team: team)
        await report("locsim-coverage")
        guard renewed.deviceIDs.contains(where: { $0.caseInsensitiveCompare(device) == .orderedSame }) else { throw StoreProfileRenewal.Failure.device }
        await report("locsim-authorization")
        guard renewed.certificates.contains(where: { $0.data == der }) else { throw LocSimIdentity.Failure.certificate }
        await report("locsim-identity")
        try check(renewed)
        await report("locsim-expiry")
        guard renewed.expirationDate > profile.expirationDate else { throw LocSimIdentity.Failure.profile }

        await report("locsim-cache")
        let (signature, _) = try CacheAppOperation.cachePayload(for: appURL)
        let object = try await context.perform {
            guard let owner = DatabaseManager.shared.activeTeam(in: context), owner.identifier == team.identifier else {
                throw LocSimIdentity.Failure.team
            }
            let matches = try context.fetch(InstalledApp.fetchRequest()).filter { $0.bundleIdentifier == id }
            let item = try matches.first ?? InstalledApp(resignedAppBundle: app, originalBundleIdentifier: id,
                certificateSerialNumber: signer.serialNumber, storeBuildVersion: nil, context: context)
            if matches.first != nil {
                item.update(resignedAppBundle: app, certificateSerialNumber: signer.serialNumber, storeBuildVersion: nil)
            }
            item.team = owner
            item.isActive = true
            item.appBundleFingerprint = signature
            item.useMainProfile = true
            item.storeApp = nil
            item.releaseTrack = nil
            try fm.createDirectory(at: item.directoryURL, withIntermediateDirectories: true)
            return item
        }
        try Task.checkCancellation()
        await report("locsim-transfer")
        try await sendIpaAfc(id, bytes)
        await report("locsim-install")
        try await installIPA(id)
        // Xcode-signed apps lack the Store-specific UTI. Use the inherited
        // tracking flag for unmodified binaries so boot reconciliation retains it.
        var legacy = UserDefaults.standard.legacySideloadedApps ?? []
        if !legacy.contains(id) { legacy.append(id); UserDefaults.standard.legacySideloadedApps = legacy }
        try await context.perform {
            try der.write(to: object.signingCertificateURL, options: .atomic)
            object.refreshedDate = Date()
            try context.save()
        }
        await report("locsim-renew")
        try await installProvisioningProfiles(renewed.data)
        try await context.perform {
            object.update(provisioningProfile: renewed)
            try context.save()
        }
        return renewed.expirationDate
        #endif
    }
}
