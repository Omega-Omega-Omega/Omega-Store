import Foundation

@main
struct TestStoreProfileRenewal {
    static func main() throws {
        typealias Plan = StoreProfileRenewal
        let base = "com.omega.store"
        let team = "EXAMPLETEA"
        let main = base + "." + team
        let widget = main + ".AltWidget"
        let group = "group." + main
        var checks = 0
        func reject(_ expected: Plan.Failure, _ test: () throws -> Void) throws {
            do {
                try test()
                preconditionFailure("Expected \(expected)")
            } catch let error as Plan.Failure {
                precondition(error == expected, "Expected \(expected), received \(error)")
                checks += 1
            }
        }
        func target(_ id: String, _ profile: String, serial: String = "0A",
                    groups: [String]? = nil, entitlement: String? = nil) -> Plan.Target {
            .init(bundleID: id, profileID: profile, team: team,
                  applicationID: entitlement ?? team + "." + profile, groups: groups ?? [group], serial: serial)
        }
        let app = target(main, main)
        let separate = target(widget, widget, serial: "0B")
        let shared = target(widget, main)
        let xcode = try Plan(base: base, team: team, targets: [separate, app])
        let loader = try Plan(base: base, team: team, targets: [app, shared])
        let solo = try Plan(base: base, team: team, targets: [app])
        precondition(xcode.requests.map(\.key) == [base, base + ".AltWidget"])
        precondition(xcode.requests.map(\.profileID) == [main, widget])
        precondition(loader.requests.map(\.profileID) == [main])
        precondition(solo.requests.map(\.profileID) == [main])
        checks += 4

        func verify(_ plan: Plan, _ index: Int, profiles: [String] = ["0A"],
                    id: String? = nil, signingTeam: String? = nil, entitlement: String? = nil,
                    groups: [String]? = nil, expires: Date = .distantFuture, devices: [String] = ["DEV1"]) throws {
            let request = plan.requests[index]
            try plan.validate(request, profileID: id ?? request.profileID, profileTeam: signingTeam ?? team,
                              applicationID: entitlement ?? team + "." + request.profileID, groups: groups ?? [group],
                              expires: expires, serials: profiles, device: "dev1", provisionedDevices: devices)
        }
        try verify(xcode, 0)
        try verify(xcode, 1, profiles: ["0b"])
        try verify(loader, 0)
        let differentSigners = try Plan(base: base, team: team, targets: [app, target(widget, main, serial: "0B")])
        try verify(differentSigners, 0, profiles: ["0A", "0B"])
        checks += 4
        try reject(.signer) { try verify(differentSigners, 0) }
        try reject(.signer) { try verify(xcode, 1) }
        try reject(.profile) { try verify(xcode, 0, id: widget) }
        try reject(.profile) { try verify(xcode, 0, signingTeam: "OTHER") }
        try reject(.profile) { try verify(xcode, 0, entitlement: team + ".*") }
        try reject(.profile) { try verify(xcode, 0, expires: .distantPast) }
        try reject(.group) { try verify(xcode, 0, groups: [group + "." + team]) }
        try reject(.device) { try verify(xcode, 0, devices: ["DEV2"]) }
        try reject(.team) { _ = try Plan(base: base, team: "OTHER", targets: [app]) }
        try reject(.target) { _ = try Plan(base: base, team: team, targets: [separate]) }
        try reject(.target) { _ = try Plan(base: base, team: team, targets: [app, app]) }
        try reject(.target) { _ = try Plan(base: base, team: team, targets: [target(main, widget)]) }
        try reject(.target) { _ = try Plan(base: base, team: team, targets: [target(main, main, entitlement: "wrong")]) }
        try reject(.group) { _ = try Plan(base: base, team: team, targets: [target(main, main, groups: [])]) }
        try reject(.signer) { _ = try Plan(base: base, team: team, targets: [target(main, main, serial: "")]) }
        print("Passed \(checks) Store and widget profile renewal checks with synthetic Xcode and Loader identities.")
    }
}
