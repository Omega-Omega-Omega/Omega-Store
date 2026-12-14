import Foundation

/// The bundled build is a direct replacement for an Xcode install. A team
/// suffix belongs in the application-identifier entitlement only.
struct LocSimIdentity: Sendable {
    static let bundleID = "com.omega.locsim"
    let team: String
    var applicationID: String { team + "." + Self.bundleID }

    struct Record: Sendable {
        let original: String
        let signed: String
        let custom: String?
        let team: String?

        var related: Bool {
            [original, signed, custom].compactMap { $0?.lowercased() }.contains {
                $0 == LocSimIdentity.bundleID || $0.hasPrefix(LocSimIdentity.bundleID + ".")
            }
        }
    }

    enum Failure: LocalizedError, Equatable {
        case team, conflict, package, profile, certificate, registration(String), install(String)

        var errorDescription: String? {
            switch self {
            case .team:
                return "Sign in with the Apple Account and team originally used for LocSim and Omega Store."
            case .conflict:
                return "My Apps already contains a different LocSim installation. Check its bundle ID and team before continuing. No second copy was created."
            case .package:
                return "The package doesn’t match the original LocSim app. Use the bundled copy in Omega Store."
            case .profile:
                return "LocSim requires an automatic signing profile for com.omega.locsim on the original team. Check your account and remove any custom profile assignment in Settings."
            case .certificate:
                return "The LocSim profile doesn’t include the signing certificate. Check your signing team and install the bundled app again to renew it in place."
            case .registration(let reason):
                return "Couldn’t register com.omega.locsim. Use the team that originally signed the app. " + reason
            case .install(let reason):
                return "iOS couldn’t complete the LocSim installation. Verify the original signing team and available app slots. " + reason
            }
        }
    }

    init(team: String, storeTeam: String?, records: [Record]) throws {
        guard !team.isEmpty, team == storeTeam else { throw Failure.team }
        let related = records.filter(\.related)
        guard related.count <= 1 else { throw Failure.conflict }
        if let app = related.first {
            guard app.original == Self.bundleID, app.signed == Self.bundleID,
                  app.custom == nil || app.custom == Self.bundleID else { throw Failure.conflict }
            guard app.team == team else { throw Failure.team }
        }
        self.team = team
    }

    func checkTarget(_ id: String, requestedID: String, hasExtensions: Bool) throws {
        guard id == Self.bundleID, requestedID == Self.bundleID, !hasExtensions else { throw Failure.package }
    }

    func checkProfile(id: String, team: String, applicationID: String?, expires: Date,
                      signingSerial: String?, permittedSerials: [String]) throws {
        guard id == Self.bundleID, team == self.team, applicationID == self.applicationID,
              expires > Date() else { throw Failure.profile }
        guard let serial = signingSerial, !serial.isEmpty,
              permittedSerials.contains(where: { $0.caseInsensitiveCompare(serial) == .orderedSame })
        else { throw Failure.certificate }
    }

    func checkSignature(id: String, entitlements: [String: any Sendable]) throws {
        guard id == Self.bundleID,
              entitlements["application-identifier"] as? String == applicationID,
              entitlements["com.apple.developer.team-identifier"] as? String == team,
              entitlements["com.apple.security.application-groups"] == nil
        else { throw Failure.profile }
    }
}
