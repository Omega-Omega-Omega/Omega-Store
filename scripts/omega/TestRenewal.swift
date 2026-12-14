import Foundation

@main struct TestRenewal {
    static func main() throws {
        typealias Policy = OmegaRenewPolicy
        var checks = 0
        func expect(_ ok: Bool, line: Int = #line) {
            precondition(ok, "Renewal check failed on line \(line)")
            checks += 1
        }
        func reject(_ test: () throws -> Void, line: Int = #line) {
            do { try test(); preconditionFailure("Accepted invalid input on line \(line)") }
            catch is Policy.Failure { checks += 1 }
            catch { preconditionFailure("Unexpected failure on line \(line): \(error)") }
        }

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func due(_ remaining: TimeInterval, _ elapsed: TimeInterval? = nil) -> Bool {
            Policy.due(expiry: now.addingTimeInterval(remaining), now: now,
                       previousAttempt: elapsed.map { now.addingTimeInterval(-$0) })
        }
        expect(!due(-1) && !due(0))
        expect(!due(259201) && due(259200))
        expect(due(86400, 10800) && !due(86400, 10799))
        expect(due(300, 1800) && !due(300, 1799))
        expect(due(300, -5))
        expect(Policy.alertOffsets == [259200, 86400, 21600, 0])

        let current = try Policy.Version("1.1.0", build: "10")
        expect(try Policy.Version("1.1", build: "10") == current)
        expect(try Policy.Version("1.1.0", build: "11") > current)
        expect(try Policy.Version("1.10.0", build: "1") > current)
        expect(try Policy.Version("1.0.9", build: "99") < current)
        for (version, build) in [("1", "0"), ("1", "-2"), ("1.2.3.4", "2"), ("1..0", "3"), ("1.0-beta", "2"), ("1", "a")] {
            reject { _ = try Policy.Version(version, build: build) }
        }

        let sha = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        let file = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("fixture.ipa")
        try Data("abc".utf8).write(to: file)
        try Policy.checkDigest(of: file, expected: sha.uppercased())
        checks += 1
        try Data("changed after review".utf8).write(to: file)
        reject { try Policy.checkDigest(of: file, expected: sha) }
        reject { try Policy.checkDigest(of: file, expected: "") }

        let prefix = "https://github.com/Omega-Omega-Omega/Omega-LocSim/releases/download/"
        let url = prefix + "store-v1.2.0/Omega-Store.ipa"
        expect(Policy.feed.absoluteString == "https://raw.githubusercontent.com/Omega-Omega-Omega/Omega-LocSim/main/omega-apps.json")
        func decode(_ body: [[String: Any]], duplicate: Bool = false, id: String = Policy.base) throws -> Policy.Update {
            let app: [String: Any] = ["bundleIdentifier": id, "versions": body]
            return try Policy.check(in: JSONSerialization.data(withJSONObject: ["apps": duplicate ? [app, app] : [app]]), current: current)
        }
        let valid: [String: Any] = ["version": "1.2.0", "buildVersion": "11", "sha256": sha, "downloadURL": url]
        guard case .available(let release) = try decode([valid]) else { preconditionFailure("Missing newer build") }
        expect(release.version > current && release.checksum == sha && release.url.absoluteString == url)
        let installed = valid.merging(["version": current.name, "buildVersion": String(current.build)], uniquingKeysWith: { _, b in b })
        expect(try decode([installed]).message == "You’re up to date.")
        let catalog = try Data(contentsOf: URL(fileURLWithPath: "SideStore/Omega/omega-apps.json"))
        var rootFeed = try JSONSerialization.jsonObject(with: catalog) as! [String: Any]
        let apps = rootFeed["apps"] as! [[String: Any]]
        let locSim = apps.first { $0["bundleIdentifier"] as? String == "com.omega.locsim" }!
        func catalogCheck(_ apps: [[String: Any]]) throws -> Policy.Update {
            rootFeed["apps"] = apps
            return try Policy.check(in: JSONSerialization.data(withJSONObject: rootFeed), current: current)
        }
        expect(try catalogCheck([locSim]).message == "No public Store release yet. You can update from Files.")
        expect(try catalogCheck([locSim, ["bundleIdentifier": Policy.base, "versions": [valid]]]).message == nil)
        reject { _ = try catalogCheck([locSim, ["bundleIdentifier": Policy.base, "versions": []]]) }
        reject { _ = try catalogCheck([["bundleIdentifier": "com.omega.locsim", "versions": []]]) }
        reject { _ = try catalogCheck([]) }
        reject { _ = try Policy.check(in: Data("broken".utf8), current: current) }
        rootFeed["sourceURL"] = "https://example.org/omega-apps.json"
        reject { _ = try catalogCheck([locSim]) }
        reject { _ = try decode([]) }
        reject { _ = try decode([valid], id: "com.omega.store.OTHER") }
        reject { _ = try decode([valid], duplicate: true) }
        reject { _ = try decode([valid.merging(["buildVersion": 11], uniquingKeysWith: { _, b in b })]) }
        reject { _ = try decode([valid.merging(["sha256": String(repeating: "g", count: 64)], uniquingKeysWith: { _, b in b })]) }
        for bad in ["http" + url.dropFirst(5), url + "?query=foo", url + "#file",
                    prefix + "../Omega-Store.ipa", prefix + "a%2Fb/Omega-Store.ipa",
                    prefix + "v1/extra/Omega-Store.ipa", prefix + "v1/Omega-Store-Beta.ipa",
                    url.replacingOccurrences(of: "github.com", with: "github.com.example.org"),
                    url.replacingOccurrences(of: "Omega-LocSim", with: "Fork")] {
            reject { _ = try decode([valid.merging(["downloadURL": bad], uniquingKeysWith: { _, b in b })]) }
        }
        expect(Policy.validAssetRedirect(URL(string: "https://release-assets.githubusercontent.com/github-production-release-asset/a")!))
        for bad in ["http://objects.githubusercontent.com/a", "https://user@objects.githubusercontent.com/a",
                    "https://example.org/a", "https://objects.githubusercontent.com:4443/a"] {
            expect(!Policy.validAssetRedirect(URL(string: bad)!))
        }

        let root = Policy.Payload.store.rawValue
        for relative in ["Info.plist", "PlugIns/AltWidgetExtension.appex/Info.plist", "SideBackup.ipa", "LocSim.omegapackage"] {
            expect(Policy.safePath(root + relative))
        }
        expect(!Policy.safePath("Payload/Other.app/Info.plist"))
        for bad in ["../bad", "bad//path", #"..\path"#, "./file", "Other.app/Info.plist",
                    "PlugIns/Evil.appex/Info.plist", "OmegaLocSim.devicepackage", "x.devicepackage/key",
                    "embedded.mobileprovision", "ALTCertificate.p12", "ALTPairingFile.mobiledevicepairing",
                    "PairingFile_Lockdown.plist", "PairingFile_RemoteRP.plist", "another.ipa", "cert.pfx",
                    "sign.pem", "priv.P8", "secret.key", "config.sideconf", "priv.cer", "profile.mobileconfig"] {
            expect(!Policy.safePath(root + bad))
        }
        for payload in [Policy.Payload.locSim, .helper] {
            expect(Policy.safePath(payload.rawValue + "Info.plist", payload: payload))
            for bad in ["embedded.mobileprovision", "Extra.ipa", "Sensitive.devicepackage", "key.p12"] {
                expect(!Policy.safePath(payload.rawValue + bad, payload: payload))
            }
        }
        let clean = ["CFBundleIdentifier": Policy.base]
        expect(Policy.validMetadata(clean, expected: Policy.base))
        expect(!Policy.validMetadata(clean, expected: "com.omega.store.AltWidget"))
        for key in ["OmegaLocSimDigest", "OmegaLocalSigningSetup", "ALTDependencies", "ALTCertificateID", "ALTDeviceID", "ALTAppGroups"] {
            expect(!Policy.validMetadata(clean.merging([key: "x"], uniquingKeysWith: { _, b in b }), expected: Policy.base))
        }
        for widget in [false, true] {
            let folder = widget ? "AltWidget" : "AltStore"
            let source = URL(fileURLWithPath: folder + "/Resources/ReleaseEntitlements.plist")
            let data = try Data(contentsOf: source)
            let values = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: any Sendable]
            try Policy.verifyEntitlements(values, widget: widget)
            checks += 1
            reject { try Policy.verifyEntitlements(values, widget: !widget) }
            let changes: [String: any Sendable] = ["application-identifier": "TEAM.*", "get-task-allow": false,
                "com.apple.security.application-groups": ["group.com.omega.store", "group.extra"],
                "com.apple.developer.team-identifier": "TEAM", "aps-environment": "production",
                "keychain-access-groups": ["TEAM.*"]]
            for (key, value) in changes {
                var bad = values
                bad[key] = value
                reject { try Policy.verifyEntitlements(bad, widget: widget) }
            }
        }
        print("Passed \(checks) renewal, release feed, SHA-256, archive and update identity checks.")
    }
}
