import Foundation

@main
struct TestLocSimIdentity {
    static func main() throws {
        typealias Identity = LocSimIdentity
        let id = "com.omega.locsim"
        let team = "EXAMPLETEA"
        let applicationID = team + "." + id
        let duplicate = id + "." + team
        let owned = Identity.Record(original: id, signed: id, custom: nil, team: team)
        let other = Identity.Record(original: "app.other", signed: "app.other." + team, custom: nil, team: team)
        var checks = 0
        func reject(_ expected: Identity.Failure, _ test: () throws -> Void) throws {
            do {
                try test()
                preconditionFailure("Expected \(expected)")
            } catch let error as Identity.Failure {
                precondition(error == expected, "Expected \(expected), received \(error)")
                checks += 1
            }
        }
        func make(_ records: [Identity.Record], storeTeam: String? = "EXAMPLETEA") throws -> Identity {
            try Identity(team: team, storeTeam: storeTeam, records: records)
        }
        // An Xcode installation has no entry in the Store database yet.
        let first = try make([other])
        let renewal = try make([owned, other])
        for identity in [first, renewal] {
            try identity.checkTarget(id, requestedID: id, hasExtensions: false)
            try identity.checkProfile(id: id, team: team, applicationID: applicationID,
                                      expires: .distantFuture, signingSerial: "0A", permittedSerials: ["12", "0a"])
            try identity.checkSignature(id: id, entitlements: ["application-identifier": applicationID,
                                                                "com.apple.developer.team-identifier": team])
            checks += 3
        }
        try reject(.team) { _ = try make([], storeTeam: "OTHER") }
        try reject(.team) { _ = try make([], storeTeam: nil) }
        try reject(.team) { _ = try make([.init(original: id, signed: id, custom: nil, team: "OTHER")]) }
        try reject(.conflict) { _ = try make([owned, owned]) }
        try reject(.conflict) { _ = try make([.init(original: id, signed: duplicate, custom: nil, team: team)]) }
        try reject(.conflict) { _ = try make([.init(original: id, signed: id, custom: "custom.id", team: team)]) }
        try reject(.conflict) { _ = try make([.init(original: "other", signed: id, custom: id, team: team)]) }
        try reject(.package) { try first.checkTarget(duplicate, requestedID: id, hasExtensions: false) }
        try reject(.package) { try first.checkTarget(id, requestedID: duplicate, hasExtensions: false) }
        try reject(.package) { try first.checkTarget(id, requestedID: id, hasExtensions: true) }
        func profile(_ bundleID: String, _ signingTeam: String, _ identifier: String,
                     _ expiration: Date = .distantFuture, _ serial: String? = "0A") throws {
            try renewal.checkProfile(id: bundleID, team: signingTeam, applicationID: identifier,
                                     expires: expiration, signingSerial: serial, permittedSerials: ["0A"])
        }
        try reject(.profile) { try profile(duplicate, team, applicationID) }
        try reject(.profile) { try profile(id, "OTHER", applicationID) }
        try reject(.profile) { try profile(id, team, "OTHER." + id) }
        try reject(.profile) { try profile(id, team, team + ".*") }
        try reject(.profile) { try profile(id, team, applicationID, .distantPast) }
        try reject(.certificate) { try profile(id, team, applicationID, .distantFuture, nil) }
        try reject(.certificate) { try profile(id, team, applicationID, .distantFuture, "BB") }
        let expected = ["application-identifier": applicationID, "com.apple.developer.team-identifier": team]
        try reject(.profile) { try first.checkSignature(id: duplicate, entitlements: expected) }
        try reject(.profile) { try first.checkSignature(id: id, entitlements: [:]) }
        try reject(.profile) {
            try first.checkSignature(id: id, entitlements: [
                "application-identifier": applicationID, "com.apple.developer.team-identifier": team,
                "com.apple.security.application-groups": ["group.com.omega.store." + team]
            ])
        }
        print("Passed \(checks) LocSim in-place installation and renewal checks with synthetic identities.")
    }
}
