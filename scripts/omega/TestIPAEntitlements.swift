// Offline fixtures only. No Apple account, signing identity, network or device.
import Foundation

@main
enum TestIPAEntitlements {
    static func main() throws {
        typealias Policy = IPAEntitlementPolicy
        typealias Claims = Policy.Claims
        let id = "org.example.Reader.TEAM"
        let source = "org.example.Reader"
        let policy = Policy(teamID: "TEAM", storeID: "com.omega.store")
        let base: Claims = [Policy.applicationID: "PREFIX." + id, Policy.team: "TEAM"]
        let memory = "com.apple.developer.kernel.increased-memory-limit"
        let audio = "inter-app-audio"
        let nfc = "com.apple.developer.nfc.readersession.formats"
        let health = "com.apple.developer.healthkit"
        let cloud = "com.apple.developer.icloud-container-identifiers"
        let protection = "com.apple.developer.default-data-protection"
        let push = "aps-environment"
        let debug = "get-task-allow"
        var checks = 0
        func check(_ condition: Bool, _ name: String) {
            precondition(condition, "Unexpected entitlement result: " + name)
            checks += 1
        }
        func resolve(_ request: Claims, _ grants: Claims = [:]) throws -> Claims {
            try policy.resolve(requested: request, grants: base.merging(grants) { _, new in new },
                               bundleID: id, sourceID: source, profileTeamID: "TEAM")
        }
        func reject(_ name: String, _ action: () throws -> Void) throws {
            do { try action(); preconditionFailure("Accepted " + name) }
            catch is Policy.Failure { checks += 1 }
        }

        let profile: Claims = [memory: true, audio: true, health: true, debug: true,
                               nfc: ["TAG", "NDEF"], cloud: ["iCloud.paper", "iCloud.other"],
                               push: "development", Policy.keychain: ["PREFIX.*"],
                               Policy.groups: ["group.org.example.Reader.TEAM", "group.com.omega.store.TEAM"],
                               Policy.domains: "*"]
        let minimal = try resolve([:], profile)
        check(minimal.count == 2, "unrequested grants remain unused")
        check(minimal[Policy.applicationID] as? String == "PREFIX." + id, "legacy App ID prefix")
        let signed = try resolve([memory: true, audio: true, health: false, push: "production",
                                  nfc: ["NDEF", "NDEF", "INVALID"], cloud: ["iCloud.paper"],
                                  Policy.keychain: ["OLD." + source, "OLD.org.example.other", "OLD.*"],
                                  Policy.groups: ["group." + source, "group.unassigned"],
                                  Policy.domains: ["applinks:example.org", "webcredentials:accounts.example.org",
                                                   "*", "invalid:foo", "applinks:*", "applinks:*.example.org"]], profile)
        check(signed[memory] as? Bool == true && signed[audio] as? Bool == true, "approved public flags")
        check(signed[health] == nil && signed[debug] == nil, "no disabled or implicit debug claim")
        check(signed[push] as? String == "development", "APNs follows the authorized environment")
        check(signed[nfc] as? [String] == ["NDEF"], "list intersection and deduplication")
        check(signed[cloud] as? [String] == ["iCloud.paper"], "no additional iCloud containers")
        check(signed[Policy.groups] as? [String] == ["group." + id], "team group remapping")
        check(signed[Policy.keychain] as? [String] == ["PREFIX." + id], "no broad keychain grant")
        check(signed[Policy.domains] as? [String] == ["applinks:example.org", "webcredentials:accounts.example.org",
                                                       "applinks:*.example.org"], "domain services only")
        let group = Policy.qualifiedGroup("group." + source, teamID: "TEAM")
        check(group == "group." + id, "first profile assignment")
        check(Policy.qualifiedGroup(group, teamID: "TEAM") == group, "repeated refresh adds no second suffix")
        check(Policy.qualifiedGroup(group + ".widget", teamID: "TEAM") == group + ".widget.TEAM", "only a final team component counts")
        let renewed = try resolve(signed, profile)
        check(NSDictionary(dictionary: signed).isEqual(to: renewed), "refresh is idempotent")
        let smaller = try resolve(signed, [debug: false, audio: false])
        check(smaller.count == 2, "removed grants on renewal")
        let privateName = "com.apple.private.synthetic"
        let unsupported: Claims = [privateName: true, "platform-application": true, "com.apple.developer.unknown": true]
        check(try resolve(unsupported, unsupported).count == 2, "unknown and private keys never pass through")
        check(try resolve([memory: 1, audio: "true"], profile).count == 2, "strict Boolean claims")
        check(try resolve([memory: true, audio: true], [memory: 1, audio: "true"]).count == 2, "strict Boolean grants")
        check(try resolve([memory: true, nfc: ["NDEF"]]).count == 2, "missing Apple grants")
        check(try resolve([debug: true], [debug: false])[debug] as? Bool == false, "debugging denied")
        check(try resolve([protection: "NSFileProtectionComplete"], [protection: "other"])[protection] == nil, "scalar mismatch")
        check(try resolve([protection: "NSFileProtectionComplete"], [protection: "NSFileProtectionComplete"])[protection] != nil, "scalar grant")
        check(try resolve([Policy.domains: ["applinks:example.org"]], [Policy.domains: ["applinks:example.net"]])[Policy.domains] == nil, "domain restriction")
        check(try resolve([Policy.groups: ["group.org.example.Other"]], [Policy.groups: ["*"]])[Policy.groups] == nil, "no wildcard group")
        check(try resolve([Policy.keychain: ["TEAM.org.example.shared"]], [Policy.keychain: ["PREFIX.org.example.shared"]])[Policy.keychain] as? [String] == ["PREFIX.org.example.shared"], "explicit shared keychain grant")
        check(try resolve([Policy.keychain: ["OTHER.org.example.shared"]], [Policy.keychain: ["OTHER.*"]])[Policy.keychain] == nil, "unrelated keychain prefix")
        check(try resolve([Policy.team: "OTHER", Policy.applicationID: "OTHER.any"])[Policy.team] as? String == "TEAM", "identity is profile controlled")
        check(try resolve([:], [Policy.applicationID: "PREFIX.org.example.*"])[Policy.applicationID] as? String == "PREFIX." + id, "concrete wildcard identity")
        try reject("unrelated App ID") { _ = try resolve([:], [Policy.applicationID: "PREFIX.org.unrelated.*"]) }
        try reject("wrong team grant") { _ = try resolve([:], [Policy.team: "OTHER"]) }
        try reject("wrong profile team") {
            _ = try policy.resolve(requested: [:], grants: base, bundleID: id, sourceID: source, profileTeamID: "OTHER")
        }
        try reject("extension borrowing main app profile") {
            _ = try policy.resolve(requested: [:], grants: base, bundleID: id + ".Widget", sourceID: source, profileTeamID: "TEAM")
        }
        for name in ["com.omega.store", "com.Omega.Store.TEAM", "com.apple.system", "com.sidestore.SideStore"] {
            try reject("reserved group " + name) {
                _ = try resolve([Policy.groups: ["group." + name]], [Policy.groups: ["group." + name]])
            }
            try reject("reserved keychain " + name) {
                _ = try resolve([Policy.keychain: ["OLD." + name]], [Policy.keychain: ["PREFIX." + name]])
            }
        }
        let root = URL(fileURLWithPath: "/synthetic/Reader.app")
        check(try Policy.relativeTarget(root, inside: root) == "", "main target path")
        check(try Policy.relativeTarget(root.appendingPathComponent("PlugIns/Reader.appex"), inside: root) == "PlugIns/Reader.appex", "extension route")
        for path in ["Frameworks/Example.framework", "PlugIns/Widget.appex/nested.appex", "../Other.app", "lib.dylib"] {
            try reject("unrelated path") { _ = try Policy.relativeTarget(root.appendingPathComponent(path), inside: root) }
        }
        print("IPA entitlement policy passed \(checks) checks")
    }
}
