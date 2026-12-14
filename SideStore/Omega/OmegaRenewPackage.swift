import Foundation
import SideSign

private final class OmegaReleaseRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let source = task.originalRequest?.url, OmegaRenewPolicy.validReleaseURL(source),
              let next = request.url, OmegaRenewPolicy.validAssetRedirect(next) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

/// A reviewed local copy is the only input to the Store replacement route.
/// The install operation checks its bytes again before extracting it.
struct OmegaRenewPackage: AppProtocol, Identifiable, Sendable {
    typealias Rules = OmegaRenewPolicy
    let id = UUID()
    let name = "Omega Store"
    let bundleIdentifier = Rules.base
    var storeApp: StoreApp? { nil }
    var url: URL? { file }
    private let file: URL
    let digest: String
    let version: Rules.Version
    let official: Bool
    let personal: Bool
    let capabilities: [String]

    var replacesPersonalInstaller: Bool {
        Rules.replacesPersonalInstaller(hasPersonalInstaller: OmegaSignedLocSim.available,
                                        currentPersonal: OmegaCatalog.personal, newPersonal: personal)
    }

    static func current() throws -> Rules.Version {
        let info = Bundle.main.infoDictionary
        return try Rules.Version(info?["CFBundleShortVersionString"] as? String ?? "",
                                 build: info?["CFBundleVersion"] as? String ?? "")
    }

    private static func download(_ url: URL) async throws -> URL {
        let isFeed = url == Rules.feed
        guard isFeed || Rules.validReleaseURL(url) else { throw Rules.Failure.feed }
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 240
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let (file, response) = try await session.download(for: URLRequest(url: url), delegate: OmegaReleaseRedirects())
        let maximum = isFeed ? 2_000_000 : 300_000_000
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, let final = http.url,
              let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              (1...maximum).contains(size), final == url || (!isFeed && Rules.validAssetRedirect(final)) else {
            try? FileManager.default.removeItem(at: file)
            throw Rules.Failure.feed
        }
        return file
    }

    static func check() async throws -> Rules.Update {
        let path = try await download(Rules.feed)
        defer { try? FileManager.default.removeItem(at: path) }
        return try Rules.check(in: Data(contentsOf: path, options: .mappedIfSafe), current: current())
    }

    static func prepare(_ release: Rules.Release) async throws -> Self {
        let source = try await download(release.url)
        defer { try? FileManager.default.removeItem(at: source) }
        return try prepare(file: source, checksum: release.checksum, published: release.version)
    }

    static func fromFiles(_ source: URL, checksum: String) throws -> Self {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        guard source.pathExtension.lowercased() == "ipa" else { throw Rules.Failure.archive }
        return try prepare(file: source, checksum: checksum, published: nil)
    }

    private static func prepare(file source: URL, checksum: String, published: Rules.Version?) throws -> Self {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("OmegaUpdate-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let copy = folder.appendingPathComponent("Store.ipa")
            let meta = try source.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
            guard meta.isRegularFile == true, meta.isSymbolicLink != true, let size = meta.fileSize,
                  (1...300_000_000).contains(size) else { throw Rules.Failure.archive }
            try fm.copyItem(at: source, to: copy)
            let preview = folder.appendingPathComponent("Review")
            defer { try? fm.removeItem(at: preview) }
            let app = try inspect(copy, digest: checksum, into: preview)
            let version = try Rules.Version(app.version, build: app.buildVersion)
            let edition = try String(contentsOf: app.fileURL.appendingPathComponent("LocSim.edition"), encoding: .utf8)
            try Rules.validateCandidate(version, current: current(), published: published, edition: edition)
            let keys = Set(app.allAppBundles.flatMap { $0.entitlements.keys })
            return Self(file: copy, digest: checksum.lowercased(), version: version, official: published != nil,
                        personal: edition == "personal", capabilities: keys.sorted())
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }

    private static func checkContents(_ file: URL, payload: Rules.Payload) throws {
        let reader = try Archive.Reader.open(at: file)
        var seen = Set<String>()
        var budget: Int64 = 800_000_000
        var foundInfo = false
        try reader.goToFirstFile()
        repeat {
            let entry = try reader.currentEntry()
            let path = entry.filename
            guard Rules.safePath(path, payload: payload), seen.insert(path.lowercased()).inserted,
                  [0, 0o040000, 0o100000].contains((entry.externalAttributes >> 16) & 0o170000),
                  (0...180_000_000).contains(entry.uncompressedSize),
                  entry.uncompressedSize <= budget, seen.count <= 25_000 else { throw Rules.Failure.archive }
            budget -= entry.uncompressedSize
            if path == payload.rawValue + "Info.plist" {
                guard entry.uncompressedSize <= 2_000_000,
                      let info = try PropertyListSerialization.propertyList(from: reader.readCurrentFile(), format: nil) as? [String: any Sendable],
                      Rules.validMetadata(info, expected: payload.bundleID) else { throw Rules.Failure.identity }
                foundInfo = true
            }
        } while reader.goToNextFile()
        guard foundInfo else { throw Rules.Failure.identity }
    }

    private static func inspect(_ file: URL, digest: String, into directory: URL) throws -> ALTApplication {
        try Rules.checkDigest(of: file, expected: digest)
        try checkContents(file, payload: .store)
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = try fm.unzipAppBundle(at: file, toDirectory: directory)
        guard let app = ALTApplication(fileURL: path), app.bundleIdentifier == Rules.base,
              app.infoPlist["CFBundleDisplayName"] as? String == "Omega Store",
              app.infoPlist["CFBundleExecutable"] as? String == "SideStore",
              app.infoPlist["CFBundlePackageType"] as? String == "APPL",
              app.infoPlist["UIFileSharingEnabled"] as? Bool == true,
              app.provisioningProfile == nil,
              let types = app.infoPlist["CFBundleURLTypes"] as? [[String: Any]],
              types.contains(where: { ($0["CFBundleURLSchemes"] as? [String])?.contains("omegastore") == true }),
              app.appExtensions.count == 1, let widget = app.appExtensions.first,
              Rules.validMetadata(widget.infoPlist, expected: Rules.base + ".AltWidget"), widget.provisioningProfile == nil,
              widget.infoPlist["CFBundleExecutable"] as? String == "AltWidgetExtension",
              widget.version == app.version, widget.buildVersion == app.buildVersion else { throw Rules.Failure.identity }
        guard ProcessInfo.processInfo.isOperatingSystemAtLeast(app.minimumiOSVersion),
              ProcessInfo.processInfo.isOperatingSystemAtLeast(widget.minimumiOSVersion),
              try Rules.Version(app.version, build: app.buildVersion) > current() else { throw Rules.Failure.version }
        try Rules.verifyEntitlements(app.entitlements, widget: false)
        try Rules.verifyEntitlements(widget.entitlements, widget: true)
        try checkContents(path.appendingPathComponent("LocSim.omegapackage"), payload: .locSim)
        try checkContents(path.appendingPathComponent("SideBackup.ipa"), payload: .helper)
        return app
    }

    func verifiedBundle(in directory: URL) throws -> ALTApplication {
        try Self.inspect(file, digest: digest, into: directory)
    }

    func verifySigned(_ app: ALTApplication, team: String, sharedProfile: Bool) throws {
        let main = Rules.base + "." + team
        guard app.bundleIdentifier == Bundle.Info.activeBundleIdentifier, app.bundleIdentifier == main,
              app.version == version.name, app.buildVersion == String(version.build),
              app.appExtensions.count == 1, app.appExtensions.first?.bundleIdentifier == main + ".AltWidget" else {
            throw Rules.Failure.profile
        }
        for item in app.allAppBundles {
            let expected = sharedProfile ? main : item.bundleIdentifier
            let entitlements = item.entitlements
            guard item.provisioningProfile?.teamIdentifier == team,
                  item.provisioningProfile?.bundleIdentifier == expected,
                  entitlements[.applicationIdentifier] as? String == team + "." + expected,
                  entitlements[.appGroups] as? [String] == ["group." + main],
                  entitlements[.keychainAccessGroups] == nil else { throw Rules.Failure.profile }
        }
    }

    func discard() {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }
}
