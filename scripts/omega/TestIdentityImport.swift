import Foundation
import Security

@main
struct TestIdentityImport {
    static func main() {
        typealias Rules = OmegaIdentityRules
        var checks = 0
        func expect(_ value: Bool, line: Int = #line) {
            precondition(value, "Identity policy failure at line \(line)")
            checks += 1
        }

        let team = "EXAMPLETEA"
        let app = "com.omega.store." + team
        let fullID = team + "." + app
        func install(active: String = app, profile: String = app, owner: String = team, full: String? = fullID) -> Bool {
            Rules.installed(team: team, active: active, profileID: profile, profileTeam: owner, applicationID: full)
        }
        expect(install())
        expect(!install(active: "com.omega.store"))
        expect(!install(profile: app + ".AltWidget"))
        expect(!install(owner: "WRONGTEAM1"))
        expect(!install(full: team + ".*"))
        expect(!install(full: nil))

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let before = now.addingTimeInterval(-10)
        let after = now.addingTimeInterval(10)
        func candidate(name: String? = "Apple Development: Test", unit: String? = team,
                       start: Date? = before, end: Date? = after) -> Bool {
            Rules.development(name: name, unit: unit, team: team, start: start, end: end, now: now)
        }
        expect(candidate())
        expect(candidate(name: "iPhone Developer: Test"))
        expect(!candidate(name: "Apple Distribution: Test"))
        expect(!candidate(name: "Test: Apple Development: Test"))
        expect(!candidate(unit: "EXAMPLETEA1"))
        expect(!candidate(unit: nil))
        expect(!candidate(start: nil))
        expect(!candidate(start: after))
        expect(!candidate(end: nil))
        expect(!candidate(end: now))

        let a = Data("first".utf8), b = Data("second".utf8), intermediate = Data("ca".utf8)
        expect(Rules.signer(permitted: [a], chain: []) == a)
        expect(Rules.signer(permitted: [a, b], chain: [intermediate, b]) == b)
        expect(Rules.signer(permitted: [a, b], chain: []) == nil)
        expect(Rules.signer(permitted: [a, b], chain: [a, b]) == nil)
        expect(Rules.signer(permitted: [a], chain: [b]) == nil)
        expect(Rules.signer(permitted: [], chain: [a]) == nil)

        func approved(remote: Data? = a, serial: String = "00AB", status: String? = "ACTIVE",
                      types: [String?] = ["IOS_DEVELOPMENT"], pinned: Bool = false) -> Bool {
            Rules.authorized(candidate: a, serial: "00ab", portal: remote,
                             portalSerial: serial, status: status, types: types, pinned: pinned)
        }
        expect(approved())
        expect(approved(status: nil, types: [nil, nil]))
        expect(approved(status: "issued", types: ["Apple Development"]))
        expect(!approved(status: "REVOKED"))
        expect(!approved(status: "EXPIRED"))
        expect(!approved(types: ["DISTRIBUTION"]))
        expect(!approved(remote: b, pinned: true))
        expect(!approved(remote: nil))
        expect(!approved(remote: Data()))
        expect(approved(remote: nil, pinned: true))
        expect(!approved(remote: nil, serial: "00AC", pinned: true))
        expect(!approved(serial: "", pinned: true))

        // Two throwaway keys are generated only in memory. No key is exported
        // or saved. A proof from the wrong key must always fail.
        func temporaryKey() -> SecKey {
            let options: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                                          kSecAttrKeySizeInBits as String: 2048,
                                          kSecPrivateKeyAttrs as String: [kSecAttrIsPermanent as String: false]]
            guard let key = SecKeyCreateRandomKey(options as CFDictionary, nil) else {
                preconditionFailure("Could not generate synthetic key")
            }
            return key
        }
        let one = temporaryKey(), two = temporaryKey()
        guard let pub = SecKeyCopyPublicKey(one) else { preconditionFailure("No test public key") }
        expect(Rules.provePair(one, pub))
        expect(!Rules.provePair(two, pub))
        expect(!Rules.provePair(pub, pub))
        print("Passed \(checks) offline signing identity checks with synthetic records and ephemeral test keys.")
    }
}
