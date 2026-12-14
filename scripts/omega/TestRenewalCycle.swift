import Foundation

/// Exercise the same policy used by the app, with an accelerated clock and
/// synthetic app names. No Apple account, notification center or device.
@main enum TestRenewalCycle {
    typealias Rules = OmegaRenewPolicy

    static func main() throws {
        var checks = 0
        func expect(_ valid: Bool, line: Int = #line) {
            precondition(valid, "Failed on line \(line)")
            checks += 1
        }
        func reject(_ action: () throws -> Void, line: Int = #line) {
            do { try action(); preconditionFailure("Unexpected acceptance on line \(line)") }
            catch is Rules.Failure { checks += 1 }
            catch { preconditionFailure("Unexpected error on line \(line): \(error)") }
        }

        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func hour(_ h: Int) -> Date { start.addingTimeInterval(Double(h) * 3600) }
        let expiration = Rules.deadline(hour(169), extensions: [hour(170), hour(168)])
        expect(expiration == hour(168))
        expect(Rules.deadline(hour(168), extensions: []) == expiration)
        expect(Rules.deadline(hour(168), extensions: [hour(169)]) == expiration)

        // Simulated callbacks start every 30 minutes. A companion app becomes
        // eligible one hour earlier. Its retry interval must not suppress Store.
        let other = "test.example"
        var attempts: [String: Date] = [:]
        func targets(_ t: Date, manual: Bool = false, automatic: Bool = true, all: Bool = true) -> [String] {
            [other, Rules.base].filter { id in
                Rules.shouldRefresh(id, expiry: id == other ? hour(167) : expiration, now: t,
                                    attempts: attempts, manual: manual, automated: automatic, includeApps: all)
            }
        }
        expect(targets(hour(96), automatic: false).isEmpty)
        expect(targets(hour(1), manual: true, automatic: false) == [Rules.base])
        expect(targets(hour(96), all: false) == [Rules.base])
        expect(targets(hour(168)).isEmpty)
        var fired: [Date] = []
        var warnings: [Rules.Reminder] = []
        var previous = start
        for tick in 0...336 {
            let now = start.addingTimeInterval(Double(tick * 1800))
            let requests = Rules.reminders(expiry: expiration, now: previous, enabled: true)
            warnings += requests.filter { $0.date <= now }
            for id in targets(now) {
                if id == Rules.base { fired.append(now) }
                attempts[id] = now
            }
            // A duplicate foreground callback at the same instant must be idle.
            expect(targets(now).isEmpty)
            previous = now
        }
        expect(fired == (Array(stride(from: 96, to: 162, by: 3)).map(hour)
                       + (0..<12).map { hour(162).addingTimeInterval(Double($0 * 1800)) }))
        expect(warnings.map(\.key) == ["72h", "24h", "6h", "0h"])
        expect(warnings.map(\.date) == [hour(96), hour(144), hour(162), hour(168)])
        expect(warnings.map(\.atExpiration) == [false, false, false, true])
        expect(Rules.reminders(expiry: expiration, now: start, enabled: false).isEmpty)
        expect(Rules.reminders(expiry: expiration, now: hour(144), enabled: true).map(\.key) == ["6h", "0h"])
        expect(Rules.reminders(expiry: expiration, now: expiration, enabled: true).isEmpty)

        // A successful retry advances both profiles. The previous warning IDs
        // are replaced, and opening the app triggers no early duplicate refresh.
        attempts = [Rules.base: hour(99)]
        let newDeadline = Rules.deadline(hour(267), extensions: [hour(267)])
        let newRequests = Rules.reminders(expiry: newDeadline, now: hour(99), enabled: true)
        expect(newRequests.map(\.date) == [hour(195), hour(243), hour(261), hour(267)])
        expect(newRequests.map(\.key) == warnings.map(\.key))
        expect(!Rules.shouldRefresh(Rules.base, expiry: newDeadline, now: expiration, attempts: attempts,
                                    manual: false, automated: true, includeApps: true))
        expect(targets(hour(100), manual: true) == [Rules.base])

        let current = try Rules.Version("1.0.0", build: "11")
        let next = try Rules.Version("1.0.0", build: "12")
        let digest = String(repeating: "a", count: 64)
        let path = "https://github.com/Omega-Omega-Omega/Omega-Store/releases/download/v1.0.0-12/Omega-Store.ipa"
        func row(_ version: Rules.Version, _ url: String) -> [String: String] {
            ["version": version.name, "buildVersion": String(version.build), "sha256": digest, "downloadURL": url]
        }
        func review(_ entries: [[String: String]], source: String = Rules.feed.absoluteString) throws -> Rules.Update {
            let app: [String: Any] = ["bundleIdentifier": Rules.base, "versions": entries]
            let catalog: [String: Any] = ["identifier": "com.omega.apps", "sourceURL": source, "apps": [app]]
            return try Rules.check(in: JSONSerialization.data(withJSONObject: catalog), current: current)
        }
        let old = row(current, path.replacingOccurrences(of: "-12/", with: "-11/"))
        let new = row(next, path)
        for items in [[old, new], [new, old]] {
            guard case .available(let selected) = try review(items) else { preconditionFailure("New build hidden") }
            expect(selected.version == next && selected.url.absoluteString == path && selected.checksum == digest)
        }
        reject { _ = try review([new, new]) }
        reject { _ = try review([new], source: "https://example.org/omega-apps.json") }
        reject { _ = try review([row(next, path.replacingOccurrences(of: "/Omega-Store/", with: "/Other/"))]) }
        reject { _ = try review([row(next, path.replacingOccurrences(of: "/v1.0.0-12/", with: "/../"))]) }
        reject { _ = try review([row(next, path + "?token=")]) }
        reject { _ = try Rules.validateCandidate(current, current: current, published: current, edition: "public") }
        reject { _ = try Rules.validateCandidate(next, current: current, published: current, edition: "public") }
        reject { _ = try Rules.validateCandidate(next, current: current, published: next, edition: "personal") }
        reject { _ = try Rules.validateCandidate(next, current: current, published: nil, edition: "other") }
        try Rules.validateCandidate(next, current: current, published: nil, edition: "personal")
        try Rules.validateCandidate(next, current: current, published: next, edition: "public")
        checks += 2
        expect(Rules.replacesPersonalInstaller(hasPersonalInstaller: true, currentPersonal: true, newPersonal: true))
        expect(Rules.replacesPersonalInstaller(hasPersonalInstaller: false, currentPersonal: true, newPersonal: false))
        expect(!Rules.replacesPersonalInstaller(hasPersonalInstaller: false, currentPersonal: false, newPersonal: false))
        expect(!Rules.replacesPersonalInstaller(hasPersonalInstaller: false, currentPersonal: true, newPersonal: true))
        print("Passed \(checks) policy checks across a simulated week, alert replacement and Store release review.")
        guard CommandLine.arguments.count == 3 else { return }
        let ipa = URL(fileURLWithPath: CommandLine.arguments[1])
        let file = URL(fileURLWithPath: CommandLine.arguments[2])
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: file))
        try Rules.checkDigest(of: ipa, expected: manifest.hash)
        let version = try Rules.Version(manifest.version, build: manifest.build)
        let prior = try Rules.Version("0.0.0", build: "1")
        try Rules.validateCandidate(version, current: prior, published: manifest.edition == "public" ? version : nil,
                                    edition: manifest.edition)
        var scanned = 0
        for payload in [Rules.Payload.store, .helper, .locSim] {
            let entries = manifest.contents[payload.rawValue] ?? []
            expect(entries.contains(payload.rawValue + "Info.plist"))
            expect(Set(entries.map { $0.lowercased() }).count == entries.count)
            for path in entries {
                expect(Rules.safePath(path, payload: payload))
                scanned += 1
            }
        }
        print("Verified SHA-256, edition, version and \(scanned) archive paths in \(version.label) (\(manifest.edition)).")
    }

    struct Manifest: Decodable {
        let hash, version, build, edition: String
        let contents: [String: [String]]
    }
}
