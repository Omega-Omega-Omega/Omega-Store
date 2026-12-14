import Foundation
import SideSign
import CodeSignKit

/// Signs ordinary IPA targets through the same public CodeSignKit entry point as
/// SideSign. Unlike the generic signer, supplies the precise, per-target claims.
enum IPAProfileSigner {
    struct Target {
        let url: URL
        let sourceID: String
        let bundleID: String
        let requested: IPAEntitlementPolicy.Claims
        let profile: ALTProvisioningProfile
    }

    static func sign(at root: URL, targets: [Target], teamID: String,
                     certificate: ALTCertificate, storeID: String) throws {
        let policy = IPAEntitlementPolicy(teamID: teamID, storeID: storeID)
        var signatures: [String: String] = [:]
        var seenIDs = Set<String>()
        let now = Date()
        for target in targets {
            let path = try IPAEntitlementPolicy.relativeTarget(target.url, inside: root)
            // Re-read the original profile bytes instead of trusting mutable metadata.
            let profile = try ALTProvisioningProfile(data: target.profile.data)
            guard signatures[path] == nil, seenIDs.insert(target.bundleID).inserted,
                  profile.creationDate <= now, profile.expirationDate > now,
                  certificate.expiryDate > now,
                  let signingDER = certificate.data,
                  profile.certificates.contains(where: { $0.data == signingDER }) else {
                throw IPAEntitlementPolicy.Failure.mismatchedProfile
            }
            let claims = try policy.resolve(requested: target.requested, grants: profile.entitlements,
                                            bundleID: target.bundleID, sourceID: target.sourceID,
                                            profileTeamID: profile.teamIdentifier)
            signatures[path] = try xml(claims)
        }
        guard signatures[""] != nil else { throw IPAEntitlementPolicy.Failure.mismatchedProfile }
        for target in targets {
            try Task.checkCancellation()
            try target.profile.data.write(to: target.url.appendingPathComponent("embedded.mobileprovision"), options: .atomic)
        }
        try Task.checkCancellation()
        let entries = signatures
        try CodeSignKit.CodeSigner.sign(
            appPath: root.path, keyData: certificate.exportP12(),
            entitlementProvider: { entries[$0] ?? "" }, progress: {}
        )
        // Verify both the target set and the resulting entitlements before
        // allowing the installation pipeline to consume the signed payload.
        guard let signed = ALTApplication(fileURL: root) else { throw IPAEntitlementPolicy.Failure.mismatchedProfile }
        for target in signed.allAppBundles {
            let path = try IPAEntitlementPolicy.relativeTarget(target.fileURL, inside: root)
            guard let expected = signatures.removeValue(forKey: path),
                  try xml(target.entitlements) == expected else {
                throw IPAEntitlementPolicy.Failure.mismatchedProfile
            }
        }
        guard signatures.isEmpty else { throw IPAEntitlementPolicy.Failure.mismatchedProfile }
    }

    private static func xml(_ claims: IPAEntitlementPolicy.Claims) throws -> String {
        let data = try PropertyListSerialization.data(fromPropertyList: claims, format: .xml, options: 0)
        return String(decoding: data, as: UTF8.self)
    }
}
