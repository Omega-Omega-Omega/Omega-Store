import Foundation
import CryptoKit
import SideSign

/// Read metadata from the same bytes the user will share. Never unpack or execute
/// a guest here. No certificates, pairing records or launch credentials are requested.
enum OmegaLivePackage {
    static let hostID = "com.kdt.livecontainer"
    static let releaseURL = URL(string: "https://github.com/LiveContainer/LiveContainer/releases/tag/nightly")!
    static let guideURL = URL(string: "https://livecontainer.github.io/docs/installation")!
    static let metadataURL = URL(string: "https://api.github.com/repos/LiveContainer/LiveContainer/releases/tags/nightly")!
    static let binaryURL = URL(string: "https://github.com/LiveContainer/LiveContainer/releases/download/nightly/LiveContainer.ipa")!
    static let openURL = URL(string: "livecontainer://livecontainer-launch?bundle-name=ui")!

    enum Problem: String, LocalizedError {
        case source = "Choose an IPA from Files or use an HTTPS link without an embedded username or password."
        case release = "The official standalone LiveContainer download couldn’t be verified. Check the release notes and try again later."
        case download = "The IPA couldn’t be downloaded. Check your connection and try again."
        case invalid = "This file doesn’t contain one readable iOS app."
        case mismatch = "The IPA doesn’t match the source’s app identifier or checksum."
        case system = "This app requires a newer version of iOS or iPadOS."
        case sensitive = "This archive contains signing or pairing material. Choose a clean IPA before sharing."
        case unsupported = "This app needs a native installation for its device services, extensions or background features."
        case locSim = "Omega LocSim needs a direct connection to your device. Install it from the Omega apps section."
        var errorDescription: String? { rawValue }
    }

    struct Asset: Decodable, Sendable {
        let name: String
        let browser_download_url: URL
        let digest: String?
        let size: Int
    }

    private struct Release: Decodable {
        let tag_name: String
        let draft: Bool
        let assets: [Asset]
    }

    struct App: Sendable {
        let id: String
        let name: String
        let version: String
        let file: URL
    }

    static func release(_ data: Data) throws -> Asset {
        guard data.count <= 1_048_576, let release = try? JSONDecoder().decode(Release.self, from: data),
              release.tag_name == "nightly", !release.draft else { throw Problem.release }
        let assets = release.assets.filter { $0.name == "LiveContainer.ipa" }
        guard assets.count == 1, let asset = assets.first, asset.browser_download_url == binaryURL,
              (1...67_108_864).contains(asset.size), let hash = asset.digest,
              hash.hasPrefix("sha256:"), validHash(String(hash.dropFirst(7))) else { throw Problem.release }
        return asset
    }

    static func usable(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.isEmpty == false && url.user == nil && url.password == nil
    }

    /// Only a public URL explicitly entered in the hub is eligible for this
    /// separate download. Repository links and files always go via iOS sharing.
    static func publicHandoff(_ input: URL) -> URL? {
        guard usable(input), input.absoluteString.utf8.count <= 1_500,
              input.port == nil || input.port == 443,
              input.query == nil, input.fragment == nil,
              input.pathExtension.lowercased() == "ipa",
              let host = input.host?.lowercased(), host.contains("."),
              let suffix = host.split(separator: ".").last,
              suffix.allSatisfy({ $0.isASCII && $0.isLetter }),
              !["local", "internal", "localhost", "home", "lan"].contains(String(suffix)),
              var result = URLComponents(string: "livecontainer://install") else { return nil }
        result.queryItems = [URLQueryItem(name: "url", value: input.absoluteString)]
        return result.url
    }

    static func nativeReason(for bundleID: String) -> Problem? {
        let id = bundleID.lowercased()
        func belongs(to prefix: String) -> Bool { id == prefix || id.hasPrefix(prefix + ".") }
        if belongs(to: "com.omega.locsim") { return .locSim }
        let native = ["com.omega.store", hostID, "com.sidestore.sidestore", "com.rileytestut.altstore",
                      "com.stikdebug.stikdebug", "com.stosvpn", "com.wireguard", "com.apple"]
        return native.contains(where: belongs) ? .unsupported : nil
    }

    private static func validHash(_ value: String) -> Bool {
        value.utf8.count == 64 && value.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    private static func verify(_ file: URL, _ hash: String) throws {
        guard validHash(hash) else { throw Problem.mismatch }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == hash.lowercased() else { throw Problem.mismatch }
    }

    /// Only the main Info.plist is decompressed. Check paths and size before
    /// reading it, including for repository versions that omit a checksum.
    static func inspect(_ file: URL, expectedID: String?, sha256: String?, host: Bool = false) throws -> App {
        if let hash = sha256 { try verify(file, hash) }
        let reader = try SideSign.Archive.Reader.open(at: file)
        try reader.goToFirstFile()
        var info: [String: Any]?
        var appRoots = Set<String>()
        var hasExtensions = false
        var hasStore = false
        var files = Set<String>()
        repeat {
            try Task.checkCancellation()
            let entry = try reader.currentEntry()
            let path = entry.filename
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            guard !path.hasPrefix("/"), !path.contains("\\"), !path.contains("\0"),
                  !parts.contains(".."), !parts.contains("."),
                  (entry.externalAttributes >> 16) & 0o170000 != 0o120000,
                  files.insert(path).inserted else { throw Problem.invalid }
            let lower = path.lowercased()
            if lower.hasSuffix(".p12") || lower.hasSuffix(".pfx") || lower.hasSuffix(".mobiledevicepairing")
                || lower.hasSuffix("/altpairingfile.dat") { throw Problem.sensitive }
            guard parts.count >= 3, parts[0] == "Payload", parts[1].hasSuffix(".app") else { continue }
            appRoots.insert(String(parts[1]))
            if parts[2] == "PlugIns" || parts[2] == "Watch" || parts[2] == "AppClips" {
                hasExtensions = true
            }
            if lower.contains("/sidestoreapp.framework/") { hasStore = true }
            guard parts.count == 3, parts[2] == "Info.plist" else { continue }
            guard info == nil, (1...2_097_152).contains(entry.uncompressedSize),
                  (1...2_097_152).contains(entry.compressedSize) else { throw Problem.invalid }
            let data = try reader.readCurrentFile()
            info = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        } while reader.goToNextFile()

        guard appRoots.count == 1, let root = appRoots.first, let info,
              info["CFBundlePackageType"] as? String == "APPL",
              let id = info["CFBundleIdentifier"] as? String, !id.isEmpty,
              let executable = info["CFBundleExecutable"] as? String, !executable.isEmpty,
              !executable.contains("/"), files.contains("Payload/\(root)/\(executable)") else { throw Problem.invalid }
        if let expectedID, expectedID != id { throw Problem.mismatch }
        if let minimum = info["MinimumOSVersion"] as? String {
            let parts = minimum.split(separator: ".").compactMap { Int($0) }
            guard let major = parts.first else { throw Problem.invalid }
            let version = OperatingSystemVersion(majorVersion: major, minorVersion: parts.count > 1 ? parts[1] : 0,
                                                 patchVersion: parts.count > 2 ? parts[2] : 0)
            guard ProcessInfo.processInfo.isOperatingSystemAtLeast(version) else { throw Problem.system }
        }
        if host {
            let schemes = (info["CFBundleURLTypes"] as? [[String: Any]])?.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
            guard id == hostID, sha256 != nil, !hasStore, executable == "LiveContainer",
                  schemes?.contains("livecontainer") == true else { throw Problem.release }
        } else {
            if let reason = nativeReason(for: id) { throw reason }
            let modes = Set(info["UIBackgroundModes"] as? [String] ?? [])
            let needsSystem: Set<String> = ["location", "voip", "bluetooth-central", "bluetooth-peripheral",
                                             "external-accessory", "remote-notification", "processing"]
            if hasExtensions || !needsSystem.isDisjoint(with: modes) || info["BGTaskSchedulerPermittedIdentifiers"] != nil {
                throw Problem.unsupported
            }
        }
        return App(id: id, name: info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String ?? id,
                   version: info["CFBundleShortVersionString"] as? String ?? "", file: file)
    }

    private static var cache: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("OmegaLiveContainer", isDirectory: true)
    }

    static func cleanup(_ file: URL) {
        let folder = file.deletingLastPathComponent()
        guard file.isFileURL, UUID(uuidString: folder.lastPathComponent) != nil,
              folder.deletingLastPathComponent().standardizedFileURL == cache.standardizedFileURL else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    private static func destination(host: Bool) throws -> URL {
        let fm = FileManager.default
        if let folders = try? fm.contentsOfDirectory(at: cache, includingPropertiesForKeys: [.creationDateKey]) {
            for folder in folders where UUID(uuidString: folder.lastPathComponent) != nil {
                if let date = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate,
                   Date().timeIntervalSince(date) > 86400 { try? fm.removeItem(at: folder) }
            }
        }
        let directory = cache.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(host ? "LiveContainer.ipa" : "Application.ipa")
    }

    static func prepare(source: URL?, bundleID: String? = nil, sha256: String? = nil) async throws -> App {
        let host = source == nil
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 45
        configuration.timeoutIntervalForResource = 360
        let session = URLSession(configuration: configuration, delegate: Redirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let file = try destination(host: host)
        do {
            var checksum = sha256
            var size: Int?
            if let source, source.isFileURL {
                guard source.pathExtension.lowercased() == "ipa" else { throw Problem.source }
                let scoped = source.startAccessingSecurityScopedResource()
                defer { if scoped { source.stopAccessingSecurityScopedResource() } }
                try FileManager.default.copyItem(at: source, to: file)
            } else {
                if host {
                    var request = URLRequest(url: metadataURL)
                    request.setValue("OmegaStore-iOS", forHTTPHeaderField: "User-Agent")
                    let (data, response) = try await session.data(for: request)
                    guard (response as? HTTPURLResponse)?.statusCode == 200, response.url == metadataURL else { throw Problem.release }
                    let asset = try release(data)
                    checksum = asset.digest.map { String($0.dropFirst(7)) }
                    size = asset.size
                }
                let remote = source ?? binaryURL
                guard usable(remote) else { throw Problem.source }
                let (temporary, response) = try await session.download(from: remote)
                guard (response as? HTTPURLResponse)?.statusCode == 200, let final = response.url, usable(final) else {
                    throw Problem.download
                }
                if let size, (try temporary.resourceValues(forKeys: [.fileSizeKey])).fileSize != size { throw Problem.release }
                try FileManager.default.moveItem(at: temporary, to: file)
            }
            try Task.checkCancellation()
            return try inspect(file, expectedID: host ? hostID : bundleID, sha256: checksum, host: host)
        } catch {
            cleanup(file)
            throw error
        }
    }

    private final class Redirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(request.url.map(OmegaLivePackage.usable) == true ? request : nil)
        }
    }
}
