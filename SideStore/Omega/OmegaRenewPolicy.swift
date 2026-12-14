import Foundation
import CryptoKit

/// Pure rules used by both the update preview and the installing operation.
enum OmegaRenewPolicy {
    static let base = "com.omega.store"
    static let feed = URL(string: "https://raw.githubusercontent.com/Omega-Omega-Omega/Omega-LocSim/main/omega-apps.json")!
    static let threshold: TimeInterval = 3 * 24 * 3600
    static let alertOffsets: [TimeInterval] = [threshold, 24 * 3600, 6 * 3600, 0]

    struct Reminder: Equatable, Sendable {
        let key: String
        let date: Date
        let atExpiration: Bool
    }

    static var alertKeys: [String] { alertOffsets.map { "\(Int($0 / 3600))h" } }

    static func reminders(expiry: Date, now: Date, enabled: Bool) -> [Reminder] {
        guard enabled else { return [] }
        return zip(alertKeys, alertOffsets).compactMap { key, lead in
            let fire = expiry.addingTimeInterval(-lead)
            return fire > now ? Reminder(key: key, date: fire, atExpiration: lead == 0) : nil
        }
    }

    static func deadline(_ main: Date, extensions: [Date]) -> Date {
        min(main, extensions.min() ?? main)
    }

    /// Each active app gets its own retry window. Reopening after one failed app
    /// refresh must never defer a newly due Store or widget.
    static func shouldRefresh(_ identifier: String, expiry: Date, now: Date, attempts: [String: Date],
                              manual: Bool, automated: Bool, includeApps: Bool) -> Bool {
        if manual { return identifier == base }
        return automated && (identifier == base || includeApps)
            && due(expiry: expiry, now: now, previousAttempt: attempts[identifier])
    }

    static func due(expiry: Date, now: Date, previousAttempt: Date?) -> Bool {
        guard expiry > now, expiry.timeIntervalSince(now) <= threshold else { return false }
        guard let previousAttempt, previousAttempt <= now else { return true }
        return now.timeIntervalSince(previousAttempt) >= (expiry.timeIntervalSince(now) <= 6 * 3600 ? 1800 : 3 * 3600)
    }

    enum Failure: LocalizedError {
        case feed, archive, hash, identity, version, signing, profile, busy
        var errorDescription: String? {
            switch self {
            case .feed: return "Couldn’t verify the official Omega Store release. Try again later."
            case .archive: return "Choose the original Omega Store IPA from the release or your local build."
            case .hash: return "The SHA-256 checksum is missing or doesn’t match this IPA."
            case .identity: return "The app, widget or entitlements differ from the expected Omega Store release."
            case .version: return "Choose a newer version or build that supports this device."
            case .signing: return "Open Set Up Signing in Omega Store setup. Updating requires a signing identity on the original team."
            case .profile: return "The new signature doesn’t match the installed Omega Store and widget. The update was stopped."
            case .busy: return "Allow the current app operation to finish before trying again."
            }
        }
    }

    struct Version: Comparable, Sendable {
        let name: String
        let build: Int
        private let parts: [Int]
        init(_ name: String, build: String) throws {
            let values = name.split(separator: ".", omittingEmptySubsequences: false)
            guard (1...3).contains(values.count), values.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
                  values.compactMap({ Int($0) }).count == values.count,
                  build.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(build), number > 0 else { throw Failure.version }
            self.name = name
            self.build = number
            parts = values.compactMap { Int($0) } + Array(repeating: 0, count: 3 - values.count)
        }
        static func < (lhs: Version, rhs: Version) -> Bool {
            lhs.parts == rhs.parts ? lhs.build < rhs.build : lhs.parts.lexicographicallyPrecedes(rhs.parts)
        }
        static func == (lhs: Version, rhs: Version) -> Bool { lhs.parts == rhs.parts && lhs.build == rhs.build }
        var label: String { "\(name) (\(build))" }
    }

    struct Release: Sendable {
        let version: Version
        let checksum: String
        let url: URL
    }

    enum Update: Sendable {
        case unpublished, current, available(Release)

        var message: String? {
            switch self {
            case .unpublished: return "No public Store release yet. You can update from Files."
            case .current: return "You’re up to date."
            case .available: return nil
            }
        }
    }

    static func check(in data: Data, current: Version) throws -> Update {
        guard data.count <= 2_000_000, let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let apps = root["apps"] as? [[String: Any]] else { throw Failure.feed }
        if root["identifier"] != nil || root["sourceURL"] != nil {
            guard root["identifier"] as? String == "com.omega.apps",
                  root["sourceURL"] as? String == feed.absoluteString else { throw Failure.feed }
        }
        let matches = apps.filter { $0["bundleIdentifier"] as? String == base }
        // The original Omega Apps catalog published LocSim before Store.
        // A missing or malformed Store version still fails verification.
        if matches.isEmpty,
           root["identifier"] as? String == "com.omega.apps",
           root["sourceURL"] as? String == feed.absoluteString,
           let locSim = apps.first(where: { $0["bundleIdentifier"] as? String == Payload.locSim.bundleID }),
           let versions = locSim["versions"] as? [[String: Any]], let latest = versions.first,
           let name = latest["version"] as? String, !name.isEmpty,
           let digest = latest["sha256"] as? String, validDigest(digest),
           let url = latest["downloadURL"] as? String,
           url.hasPrefix("https://github.com/Omega-Omega-Omega/Omega-LocSim/releases/download/") {
            return .unpublished
        }
        guard matches.count == 1, let versions = matches[0]["versions"] as? [[String: Any]],
              !versions.isEmpty else { throw Failure.feed }
        // Ordering changes in the catalog must not hide a newer build. Reject
        // conflicting entries for the same version rather than trusting the first.
        let releases = try versions.map { entry -> Release in
            guard let version = entry["version"] as? String, let build = entry["buildVersion"] as? String,
                  let hash = entry["sha256"] as? String, validDigest(hash),
                  let path = entry["downloadURL"] as? String, let url = URL(string: path),
                  validReleaseURL(url), path == url.absoluteString else { throw Failure.feed }
            return Release(version: try Version(version, build: build), checksum: hash.lowercased(), url: url)
        }.sorted { $0.version > $1.version }
        guard let release = releases.first,
              zip(releases, releases.dropFirst()).allSatisfy({ $0.version != $1.version }) else { throw Failure.feed }
        return release.version > current ? .available(release) : .current
    }

    static func validateCandidate(_ candidate: Version, current: Version, published: Version?, edition: String) throws {
        guard candidate > current,
              published == nil || (published?.name == candidate.name && published?.build == candidate.build)
        else { throw Failure.version }
        guard edition == "public" || (edition == "personal" && published == nil) else { throw Failure.identity }
    }

    static func replacesPersonalInstaller(hasPersonalInstaller: Bool, currentPersonal: Bool, newPersonal: Bool) -> Bool {
        hasPersonalInstaller || (currentPersonal && !newPersonal)
    }

    static func validReleaseURL(_ url: URL) -> Bool {
        let prefixes = ["Omega-LocSim", "Omega-Store"].map {
            "https://github.com/Omega-Omega-Omega/\($0)/releases/download/"
        }
        guard let prefix = prefixes.first(where: { url.absoluteString.hasPrefix($0) }) else { return false }
        let parts = url.absoluteString.dropFirst(prefix.count).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[1] == "Omega-Store.ipa" else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part != "." && part != ".." && part.allSatisfy {
                $0.isASCII && ($0.isLetter || $0.isNumber || "-._".contains($0))
            }
        }
    }

    static func validAssetRedirect(_ url: URL) -> Bool {
        url.scheme == "https" && url.user == nil && url.password == nil && url.port == nil &&
        ["release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(url.host ?? "")
    }

    static func validDigest(_ value: String) -> Bool {
        value.count == 64 && value.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    static func checkDigest(of file: URL, expected: String) throws {
        guard validDigest(expected) else { throw Failure.hash }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 512 * 1024), !chunk.isEmpty { hash.update(data: chunk) }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == expected.lowercased() else { throw Failure.hash }
    }

    enum Payload: String {
        case store = "Payload/OmegaStore.app/"
        case helper = "Payload/SideBackup.app/"
        case locSim = "Payload/StikDebug.app/"

        var bundleID: String {
            switch self {
            case .store: return base
            case .helper: return base + ".SideBackup"
            case .locSim: return "com.omega.locsim"
            }
        }
    }

    static func safePath(_ path: String, payload: Payload = .store) -> Bool {
        if path == "Payload/" { return true }
        let root = payload.rawValue
        guard path.hasPrefix(root), !path.contains("\\"), !path.contains("\0"), !path.contains("//") else { return false }
        let privateSuffixes = [".devicepackage", ".p12", ".pfx", ".p8", ".mobileprovision", ".provisionprofile",
                               ".mobiledevicepairing", ".mobileconfig", ".sideconf", ".pem", ".key", ".keychain",
                               ".keychain-db", ".cer", ".crt", ".der", "pairingfile_lockdown.plist", "pairingfile_remoterp.plist"]
        for name in path.dropFirst(root.count).split(separator: "/") {
            let lower = name.lowercased()
            guard name != ".", name != "..", !lower.hasSuffix(".app"),
                  !privateSuffixes.contains(where: lower.hasSuffix) else { return false }
            if lower.hasSuffix(".appex") {
                guard payload == .store, name == "AltWidgetExtension.appex",
                      path.hasPrefix(root + "PlugIns/AltWidgetExtension.appex/") else { return false }
            }
            if lower.hasSuffix(".ipa") || lower.hasSuffix(".omegapackage") {
                guard payload == .store, [root + "LocSim.omegapackage", root + "SideBackup.ipa"].contains(path) else { return false }
            }
        }
        return true
    }

    static func validMetadata(_ info: [String: any Sendable], expected: String) -> Bool {
        info["CFBundleIdentifier"] as? String == expected &&
        ["OmegaLocSimDigest", "OmegaLocalSigningSetup", "ALTDependencies", "ALTCertificateID", "ALTDeviceID", "ALTAppGroups"].allSatisfy { info[$0] == nil }
    }

    static func verifyEntitlements(_ values: [String: any Sendable], widget: Bool) throws {
        let id = base + (widget ? ".AltWidget" : "")
        let allowed: Set<String> = ["application-identifier", "com.apple.developer.team-identifier",
            "com.apple.security.application-groups", "get-task-allow", "com.apple.developer.siri", "aps-environment"]
        guard Set(values.keys).isSubset(of: allowed),
              values["application-identifier"] as? String == "XYZ0123456." + id,
              values["com.apple.developer.team-identifier"] as? String == "XYZ0123456",
              values["com.apple.security.application-groups"] as? [String] == ["group." + base],
              values["get-task-allow"] as? Bool == true else { throw Failure.identity }
        if let environment = values["aps-environment"] {
            guard !widget, environment as? String == "development" else { throw Failure.identity }
        }
        if let siri = values["com.apple.developer.siri"] {
            guard !widget, siri as? Bool == true else { throw Failure.identity }
        }
    }
}
