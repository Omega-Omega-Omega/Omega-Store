import Foundation
import MinimuxerCommon

@main
struct TestHandoff {
    static func main() throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let fm = FileManager.default
        let combined = dir.appendingPathComponent("incoming.xml")
        let remote = dir.appendingPathComponent("remote.xml")
        let lockdown = dir.appendingPathComponent("lockdown.xml")
        let handoff = PairingHandoff(combined: combined, remote: remote, lockdown: lockdown, supportsRemote: true)
        let legacy = PairingHandoff(combined: combined, remote: remote, lockdown: lockdown, supportsRemote: false)

        let fields = ["WiFiMACAddress", "SystemBUID", "RootPrivateKey", "HostPrivateKey", "HostID",
                      "RootCertificate", "UDID", "EscrowBag", "HostCertificate", "DeviceCertificate"]
        let old = Dictionary(uniqueKeysWithValues: fields.map { ($0, "test") })
        let modern = ["private_key": "test", "public_key": "test", "identifier": "test"]
        let both = old.merging(modern) { a, _ in a }
        func xml(_ dictionary: [String: String]) throws -> Data {
            try PropertyListSerialization.data(fromPropertyList: dictionary, format: .xml, options: 0)
        }
        var checks = 0
        func check(_ condition: @autoclosure () throws -> Bool, _ title: String) rethrows {
            let passed = try condition()
            precondition(passed, title)
            checks += 1
        }

        try check(handoff.migrate(preferred: nil, current: nil) == nil, "no handoff")
        let text = String(decoding: try xml(both), as: UTF8.self)
        try check(handoff.parseForImport(text, preferred: .lockdown).mode == .lockdown, "manual lockdown import")
        try check(handoff.parseForImport(text, preferred: .rppairing).mode == .rppairing, "manual Remote import")
        try xml(both).write(to: combined)
        try check(handoff.migrate(preferred: nil, current: nil) == .rppairing, "modern default")
        check(!fm.fileExists(atPath: combined.path), "processed handoff removed")
        let remoteFile = try String(contentsOf: remote, encoding: .utf8)
        let oldFile = try String(contentsOf: lockdown, encoding: .utf8)
        try check(PairingFileParser.parse(content: remoteFile).mode == .rppairing, "remote split")
        try check(PairingFileParser.parse(content: oldFile).mode == .lockdown, "lockdown split")
        check(!remoteFile.contains("HostPrivateKey") && !oldFile.contains("private_key"), "key separation")
        try check(handoff.migrate(preferred: .lockdown, current: .rppairing) == .lockdown, "preference")
        try check(handoff.migrate(preferred: nil, current: .lockdown) == .lockdown, "persisted choice")
        try check(legacy.migrate(preferred: nil, current: .rppairing) == .lockdown, "legacy split")
        try fm.removeItem(at: remote)
        try xml(both).write(to: combined)
        try check(legacy.migrate(preferred: nil, current: nil) == .lockdown, "legacy default")
        check(!fm.fileExists(atPath: remote.path), "legacy ignores unsupported remote data")
        try xml(modern).write(to: combined)
        try check(handoff.migrate(preferred: .lockdown, current: nil) == .rppairing, "remote-only data")
        try xml(old).write(to: combined)
        try check(handoff.migrate(preferred: .rppairing, current: nil) == .lockdown, "lockdown-only data")
        try Data("invalid".utf8).write(to: combined)
        check((try? handoff.migrate(preferred: nil, current: nil)) == nil, "reject malformed data")
        check(fm.fileExists(atPath: combined.path), "malformed handoff preserved")
        try check(String(contentsOf: remote, encoding: .utf8) == remoteFile, "prior record intact")
        try xml(both).write(to: combined)
        let broken = PairingHandoff(combined: combined, remote: dir.appendingPathComponent("absent/path"),
                                    lockdown: lockdown, supportsRemote: true)
        check((try? broken.migrate(preferred: nil, current: nil)) == nil, "write failed")
        check(fm.fileExists(atPath: combined.path), "failed handoff preserved for retry")
        print("Passed \(checks) pairing handoff checks with synthetic XML.")

        checks = 0
        let policy = StoreSigningPolicy(storeID: "com.omega.store")
        let store = "com.omega.store.TEAM"
        let app = "com.omega.locsim.TEAM"
        let widget = store + ".AltWidget"
        func allows(_ bundleID: String, as purpose: StoreSigningPolicy.Purpose = .install,
                    signedID: String? = nil, group: String? = nil, keychain: String? = nil) -> Bool {
            var entitlements: [String: any Sendable] = ["application-identifier": "TEAM." + (signedID ?? bundleID)]
            if let group { entitlements["com.apple.security.application-groups"] = [group] }
            if let keychain { entitlements["keychain-access-groups"] = [keychain] }
            return policy.allows(bundleID: bundleID, entitlements: entitlements, purpose: purpose)
        }
        check(allows(store, as: .storeMaintenance, group: "group." + store), "store self refresh")
        check(allows(widget, as: .storeMaintenance, signedID: store), "shared widget profile")
        check(allows(widget, as: .storeMaintenance), "separate widget profile")
        check(!allows(app, as: .storeMaintenance), "wrong maintenance app")
        check(allows(app, group: "group." + app, keychain: "TEAM." + app), "ordinary IPA")
        check(allows("com.omega.storefront", keychain: "TEAM.com.omega.storefront"), "similar name")
        check(!allows(store), "reserved store ID")
        check(!allows(widget, signedID: app), "reserved widget ID")
        check(!allows(app, signedID: store), "reserved profile ID")
        check(!allows(app, group: "group." + store), "private group grant")
        check(!allows(app, group: "group.com.Omega.Store"), "group case variant")
        check(!allows(app, keychain: "TEAM." + store), "private Keychain grant")
        check(!allows(app, keychain: "TEAM.*"), "broad Keychain grant")
        check(!allows(app, keychain: "TEAM.com.omega.*"), "partial wildcard")
        check(allows(app, as: .backupHelper, group: "group." + store), "temporary backup group")
        check(!allows(app, as: .backupHelper, keychain: "TEAM." + store), "backup has no store Keychain grant")
        check(!policy.allows(bundleID: app, entitlements: [:], purpose: .install), "missing signed identity")
        print("Passed \(checks) signing isolation checks with synthetic entitlements.")

        checks = 0
        let payload = dir.appendingPathComponent("Test.app")
        let nested = payload.appendingPathComponent("Resources")
        let asset = nested.appendingPathComponent("Omega.ipa")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        check(AppBundleFingerprint.compute(for: asset) == nil, "invalid file")
        var bytes = Data(repeating: 0, count: 1024 * 1024 + 1)
        try bytes.write(to: asset)
        let original = AppBundleFingerprint.compute(for: payload)
        check(original?.count == 64, "hash present")
        bytes[bytes.count - 1] = 1
        try bytes.write(to: asset)
        check(AppBundleFingerprint.compute(for: payload) != original, "same-length change past chunk boundary")
        bytes[bytes.count - 1] = 0
        try bytes.write(to: asset)
        try Data("profile".utf8).write(to: payload.appendingPathComponent("embedded.mobileprovision"))
        check(AppBundleFingerprint.compute(for: payload) == original, "stable across rewrites and profile changes")
        let link = nested.appendingPathComponent("link")
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "..")
        let linked = AppBundleFingerprint.compute(for: payload)
        check(linked != nil && linked != original, "link hashed without following a cycle")
        try fm.removeItem(at: link)
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "missing")
        check(AppBundleFingerprint.compute(for: payload) != linked, "link target change")
        print("Passed \(checks) IPA payload cache checks.")
    }
}
