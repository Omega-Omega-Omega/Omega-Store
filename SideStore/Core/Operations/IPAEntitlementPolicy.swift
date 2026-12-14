// Resolve the rights of one ordinary IPA target, independently of its siblings.
// Apple's signed profile is an allowlist, not a set of defaults to copy into the
// signature. See TN3125, "What entitlements is the app allowed to claim?"
import Foundation
import CoreFoundation

struct IPAEntitlementPolicy: Sendable {
    typealias Claims = [String: any Sendable]

    let teamID: String
    let storeID: String

    // CodeSignKit asks for the root bundle as an empty relative path and each
    // extension as its relative directory. Do not grant app rights to libraries.
    static func relativeTarget(_ url: URL, inside root: URL) throws -> String {
        let app = root.resolvingSymlinksInPath().standardizedFileURL.path
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        if app == path { return "" }
        let plugins = app + "/PlugIns/"
        guard path.hasPrefix(plugins), path.lowercased().hasSuffix(".appex"),
              !path.dropFirst(plugins.count).contains("/") else { throw Failure.mismatchedProfile }
        return String(path.dropFirst(app.count + 1))
    }

    enum Failure: LocalizedError {
        case mismatchedProfile, protectedIdentifier

        var errorDescription: String? {
            switch self {
            case .mismatchedProfile:
                return "The profile must cover this app and team. If the app has extensions, use a matching profile for each one."
            case .protectedIdentifier:
                return "This app requests an identifier reserved for system or store data."
            }
        }
    }

    static let applicationID = "application-identifier"
    static let team = "com.apple.developer.team-identifier"
    static let groups = "com.apple.security.application-groups"
    static let keychain = "keychain-access-groups"
    static let domains = "com.apple.developer.associated-domains"

    // Public capabilities only. A recognized name never implies a grant.
    private static let flags: Set<String> = [
        "inter-app-audio", "game-center", "in-app-purchase",
        "com.apple.developer.game-center",
        "com.apple.developer.kernel.increased-memory-limit",
        "com.apple.developer.kernel.increased-debugging-memory-limit",
        "com.apple.developer.kernel.extended-virtual-addressing",
        "com.apple.developer.siri",
        "com.apple.developer.networking.multipath",
        "com.apple.developer.networking.HotspotConfiguration",
        "com.apple.developer.networking.wifi-info",
        "com.apple.developer.networking.multicast",
        "com.apple.external-accessory.wireless-configuration",
        "com.apple.developer.authentication-services.autofill-credential-provider",
        "com.apple.developer.healthkit",
        "com.apple.developer.healthkit.background-delivery",
        "com.apple.developer.homekit",
        "com.apple.developer.usernotifications.critical-alerts",
        "com.apple.developer.usernotifications.time-sensitive",
        "com.apple.developer.usernotifications.communication",
        "com.apple.developer.group-session",
        "com.apple.developer.weatherkit",
        "com.apple.developer.carplay-maps",
        "com.apple.developer.carplay-audio",
        "com.apple.developer.family-controls",
        "com.apple.developer.maps"
    ]

    private static let lists: Set<String> = [
        "com.apple.developer.applesignin", "com.apple.developer.icloud-services",
        "com.apple.developer.icloud-container-identifiers",
        "com.apple.developer.ubiquity-container-identifiers",
        "com.apple.developer.healthkit.access", "com.apple.developer.user-fonts",
        "com.apple.developer.networking.vpn.api",
        "com.apple.developer.networking.networkextension",
        "com.apple.developer.nfc.readersession.formats",
        "com.apple.developer.in-app-payments",
        "com.apple.developer.pass-type-identifiers"
    ]

    private static let scalars: Set<String> = [
        "com.apple.developer.default-data-protection",
        "com.apple.developer.ubiquity-kvstore-identifier",
        "com.apple.developer.ClassKit-environment",
        "com.apple.developer.devicecheck.appattest-environment",
        "com.apple.developer.icloud-container-environment"
    ]

    // Plist integers bridge to Bool in Swift. Only actual Boolean grants count.
    private static func flag(_ value: (any Sendable)?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    private static func identifier(_ value: String) -> Bool {
        !value.isEmpty && !value.hasPrefix(".") && !value.hasSuffix(".") && !value.contains("..")
            && value.utf8.allSatisfy { byte in
                (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte)
                    || byte == 45 || byte == 46
            }
    }

    private func reserved(_ name: String) -> Bool {
        let lower = name.lowercased()
        return [storeID.lowercased(), "com.apple", "com.sidestore", "com.rileytestut.altstore"]
            .contains { lower == $0 || lower.hasPrefix($0 + ".") }
    }

    // The refresh cache may contain the previous, already qualified identifier.
    static func qualifiedGroup(_ group: String, teamID: String) -> String {
        group.hasSuffix("." + teamID) ? group : group + "." + teamID
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    // Domain-service syntax is specific to this entitlement. A grant of "*" must
    // never become a literal value in the signature or authorize another key.
    private static func validDomain(_ value: String) -> Bool {
        let pair = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard pair.count == 2, ["applinks", "appclips", "webcredentials", "activitycontinuation"].contains(String(pair[0])) else { return false }
        let components = pair[1].components(separatedBy: "?")
        guard components.count == 1 || (components.count == 2 &&
            ["mode=developer", "mode=managed", "mode=developer+managed"].contains(components[1])) else { return false }
        let host = components[0]
        let name = host.hasPrefix("*.") ? String(host.dropFirst(2)) : host
        return name.contains(".") && identifier(name)
    }

    func resolve(requested: Claims, grants: Claims, bundleID: String, sourceID: String,
                 profileTeamID: String) throws -> Claims {
        guard teamID == profileTeamID, Self.identifier(teamID), !teamID.contains("."),
              Self.identifier(bundleID), let appGrant = grants[Self.applicationID] as? String,
              let separator = appGrant.firstIndex(of: ".") else { throw Failure.mismatchedProfile }
        let prefix = String(appGrant[..<separator])
        let pattern = String(appGrant[appGrant.index(after: separator)...])
        // Legacy app ID prefixes may differ from the developer team identifier.
        guard Self.identifier(prefix),
              pattern == bundleID || pattern == "*" ||
                (pattern.hasSuffix(".*") && bundleID.hasPrefix(pattern.dropLast())) else {
            throw Failure.mismatchedProfile
        }
        guard !reserved(bundleID) else { throw Failure.protectedIdentifier }
        let appID = prefix + "." + bundleID
        var output: Claims = [Self.applicationID: appID]
        if let grantedTeam = grants[Self.team] {
            guard grantedTeam as? String == teamID else { throw Failure.mismatchedProfile }
            output[Self.team] = teamID
        }

        for (key, request) in requested {
            guard let grant = grants[key] else { continue }
            switch key {
            case Self.groups:
                guard let requestedGroups = request as? [String], let permitted = grant as? [String] else { continue }
                var groups: [String] = []
                for group in requestedGroups where group.hasPrefix("group.") && Self.identifier(group) {
                    let name = String(group.dropFirst("group.".count))
                    guard !reserved(name) else { throw Failure.protectedIdentifier }
                    // Portal assignment appends the current team exactly once.
                    let candidate = Self.qualifiedGroup(group, teamID: teamID)
                    if permitted.contains(candidate) { groups.append(candidate) }
                    else if permitted.contains(group) { groups.append(group) }
                }
                if !groups.isEmpty { output[key] = Self.unique(groups) }
            case Self.keychain:
                guard let requestedGroups = request as? [String], let permitted = grant as? [String] else { continue }
                var groups: [String] = []
                for group in requestedGroups where Self.identifier(group) {
                    guard let dot = group.firstIndex(of: ".") else { continue }
                    let name = String(group[group.index(after: dot)...])
                    let ungrouped = name.lowercased().hasPrefix("group.") ? String(name.dropFirst(6)) : name
                    guard !reserved(ungrouped) else {
                        throw Failure.protectedIdentifier
                    }
                    // A team wildcard authorizes the app's own keychain only here.
                    // Cross-app sharing also needs an explicit, concrete profile entry.
                    let own = name == sourceID || name == bundleID
                    let mapped = own ? appID : prefix + "." + name
                    if permitted.contains(mapped) || (own && permitted.contains(prefix + ".*")) {
                        groups.append(mapped)
                    }
                }
                if !groups.isEmpty { output[key] = Self.unique(groups) }
            case Self.domains:
                guard let domains = request as? [String] else { continue }
                let allowed = (grant as? [String]) ?? (grant as? String).map { [$0] } ?? []
                let subset = domains.filter { Self.validDomain($0) && (allowed.contains("*") || allowed.contains($0)) }
                if !subset.isEmpty { output[key] = Self.unique(subset) }
            case "aps-environment":
                let environments = ["development", "production"]
                if let wanted = request as? String, environments.contains(wanted),
                   let current = grant as? String, environments.contains(current) { output[key] = current }
            case "get-task-allow":
                if let wanted = Self.flag(request), let allowed = Self.flag(grant) { output[key] = wanted && allowed }
            case _ where Self.flags.contains(key):
                if Self.flag(request) == true && Self.flag(grant) == true { output[key] = true }
            case _ where Self.scalars.contains(key):
                if let value = request as? String, !value.isEmpty, !value.contains("*"),
                   value == grant as? String { output[key] = value }
            case _ where Self.lists.contains(key):
                guard let wanted = request as? [String], let permitted = grant as? [String] else { continue }
                let subset = wanted.filter { !$0.isEmpty && !$0.contains("*") && permitted.contains($0) }
                if !subset.isEmpty { output[key] = Self.unique(subset) }
            default:
                // Includes private platform rights, unknown keys and all metadata.
                continue
            }
        }
        return output
    }
}
