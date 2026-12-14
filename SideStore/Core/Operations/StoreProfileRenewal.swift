import Foundation

/// Renew the profiles authorizing the *installed* executables. Loader can
/// share its profile with the widget. Xcode signs the widget separately.
struct StoreProfileRenewal: Sendable {
    struct Target: Sendable {
        let bundleID: String
        let profileID: String
        let team: String
        let applicationID: String?
        let groups: [String]
        let serial: String
    }

    struct Request: Sendable {
        let key: String
        let profileID: String
        var serials: Set<String>
    }

    enum Failure: LocalizedError, Equatable {
        case team, target, group, signer, missingID, profile, device

        var errorDescription: String? {
            switch self {
            case .team: return "Use the same signing team that installed Omega Store."
            case .target: return "Couldn’t verify the installed Omega Store or widget identity."
            case .group: return "The signing profile must include Omega Store’s shared app group."
            case .signer: return "The profile doesn’t authorize the installed signing certificate. Renew with the original team or reinstall Omega Store with Omega Loader."
            case .missingID: return "Apple didn’t return the installed Omega Store or widget App ID for this team."
            case .profile: return "Apple didn’t return a valid profile for this Omega Store installation."
            case .device: return "This device isn’t included in the new profile. Check device registration with the original signing team."
            }
        }
    }

    let requests: [Request]
    private let team: String
    private let group: String

    init(base: String, team: String, targets: [Target]) throws {
        let main = base + "." + team
        let widget = main + ".AltWidget"
        let sharedGroup = "group." + main
        guard !team.isEmpty, targets.allSatisfy({ $0.team == team }) else { throw Failure.team }
        let ids = Set(targets.map(\.bundleID))
        guard ids.count == targets.count, ids.contains(main), ids.isSubset(of: [main, widget]) else {
            throw Failure.target
        }
        var signers: [String: Set<String>] = [:]
        for target in targets {
            guard target.profileID == main || target.profileID == target.bundleID,
                  target.applicationID == team + "." + target.profileID else { throw Failure.target }
            guard target.groups.contains(sharedGroup) else { throw Failure.group }
            guard !target.serial.isEmpty else { throw Failure.signer }
            signers[target.profileID, default: []].insert(target.serial.uppercased())
        }
        self.team = team
        self.group = sharedGroup
        self.requests = [main, widget].compactMap { id in
            guard let serials = signers[id] else { return nil }
            return Request(key: id == main ? base : base + ".AltWidget", profileID: id, serials: serials)
        }
    }

    func validate(_ request: Request, profileID: String, profileTeam: String,
                  applicationID: String?, groups: [String], expires: Date, serials: [String],
                  device: String, provisionedDevices: [String]) throws {
        guard profileID == request.profileID, profileTeam == team,
              applicationID == team + "." + profileID, expires > Date() else { throw Failure.profile }
        guard groups.contains(group) else { throw Failure.group }
        guard request.serials.isSubset(of: serials.map({ $0.uppercased() })) else { throw Failure.signer }
        guard !device.isEmpty, provisionedDevices.contains(where: { $0.caseInsensitiveCompare(device) == .orderedSame })
        else { throw Failure.device }
    }
}
