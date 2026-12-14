import Foundation
import CryptoKit
import SideSign

@main enum LiveTests {
    typealias Package = OmegaLivePackage
    typealias Problem = Package.Problem
    static let tmp = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

    static func archive(id: String = "example.music", mode: String? = nil, extra: String? = nil) throws -> URL {
        let file = tmp.appendingPathComponent(UUID().uuidString + ".ipa")
        let writer = try SideSign.Archive.Writer.create(at: file)
        var info: [String: Any] = ["CFBundleIdentifier": id, "CFBundleName": "Music",
            "CFBundlePackageType": "APPL", "CFBundleExecutable": "Music", "MinimumOSVersion": "15.0"]
        if let mode { info["UIBackgroundModes"] = [mode] }
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0)
        try writer.writeFile(path: "Payload/Music.app/Info.plist", data: plist, permissions: 0o644)
        try writer.writeFile(path: "Payload/Music.app/Music", data: Data([1]), permissions: 0o755)
        if let extra { try writer.writeFile(path: extra, data: Data([2]), permissions: 0o644) }
        try writer.close()
        return file
    }

    static func reject(_ failure: Problem, _ work: () throws -> Void) throws {
        do { try work() } catch let actual as Problem {
            precondition(failure == actual, "Unexpected rejection \(actual)")
            return
        }
        fatalError("Expected rejection \(failure)")
    }

    @MainActor static func verifyShortcuts() throws {
        typealias Shortcuts = OmegaLiveShortcuts
        let directory = tmp.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let base = "livecontainer://livecontainer-launch?"
        let query = "bundle-name=com.example.Reader.app"
        let link = base + query
        let first = "container-folder-name=F86C0C2F-BFFA-4C7F-B9BE-2C7AF9076CBC"
        precondition(Shortcuts.launchURL(link)?.absoluteString == link)
        precondition(Shortcuts.launchURL(base + first + "&" + query)?.absoluteString == link + "&" + first)
        precondition(Shortcuts.launchURL(base + "bundle-name=com.example.Reader_1234.app") != nil)
        for bad in [
            "", "livecontainer://", "livecontainer://install?url=https://example.org/file.ipa",
            "https://livecontainer-launch?" + query, "livecontainer://user@livecontainer-launch?" + query,
            "livecontainer://livecontainer-launch:443?" + query, "livecontainer://livecontainer-launch/?" + query,
            link + "#guest", link + "&" + query, link + "&jit=true", link + "&open-url=abc",
            link + "&container-folder-name=..", link + "&container-folder-name=a%2fb",
            link + "&container-folder-name=", link + "&" + first + "&" + first,
            base + "bundle-name=ui", base + "bundle-name=../file.app", base + "bundle-name=%2e%2e%2ffile.app",
            base + "bundle-name=com.example.%252Ffile.app", base + "bundle-name=com.example.Reader.app%00",
            base + "bundle-name=App.app%26open-url%3Dabc", base + "bundle-name=https://example.org/file.app",
            base + "bundle-name=com.omega.locsim.app", base + "bundle-name=com.omega.store.TEAM.app",
            base + "bundle-name=com.kdt.livecontainer.app", base + "bundle-name=" + String(repeating: "x", count: 256) + ".app"
        ] {
            precondition(Shortcuts.launchURL(bad) == nil, "Invalid guest link was accepted")
        }
        var list = Shortcuts(directory: directory)
        try list.save(" Reader ", link: link)
        let existing = list.items[0]
        precondition(existing.name == "Reader")
        try list.save("Travel", link: link + "&" + first)
        precondition(Shortcuts(directory: directory).items == list.items)
        func rejectShortcut(_ reason: Shortcuts.Issue, _ name: String, _ url: String) throws {
            do { try list.save(name, link: url) } catch let issue as Shortcuts.Issue {
                precondition(issue == reason)
                return
            }
            fatalError("Invalid shortcut saved")
        }
        try rejectShortcut(.duplicateURL, "Copy", base + first + "&" + query)
        try rejectShortcut(.duplicateURL, "Copy", base + "bundle-name=com.example.%52eader.app")
        try rejectShortcut(.duplicateName, "READER", base + "bundle-name=Other.app")
        try rejectShortcut(.invalidName, " ", link)
        try rejectShortcut(.invalidName, "Name\nForged", link)
        try rejectShortcut(.invalidURL, "Other", "livecontainer://install?url=https://example.org/a.ipa")
        try list.save("Books", link: link, replacing: existing.id)
        list.reload()
        precondition(list.items[0].id == existing.id && list.items[0].name == "Books" && list.items.count == 2)
        try list.remove(existing.id)
        precondition(Shortcuts(directory: directory).items.count == 1)
        let forged = Shortcuts.Item(id: UUID(), name: "Unknown", url: URL(string: "https://example.org/app.ipa")!)
        let data = try JSONEncoder().encode(list.items + [forged] + list.items)
        try data.write(to: directory.appendingPathComponent("Shortcuts-v1.json"))
        list.reload()
        precondition(list.items.count == 1 && list.items[0].name == "Travel")
        var events = [String]()
        let guest = OmegaLiveChoice(native: { events.append("native") }, cancel: { events.append("cancel") })
        guest.cancel()
        guest.performNative()
        guest.cancel()
        let native = OmegaLiveChoice(native: { events.append("native") }, cancel: { events.append("cancel") })
        native.performNative()
        native.cancel()
        native.performNative()
        precondition(events == ["cancel", "native"])
        print("Guest link validation, uniqueness, persistence, edit, removal and single-shot callback checks passed.")
    }

    // Opt in to the real, unmodified iOS artifact from the UTM project's public release.
    // Pin the original asset digest rather than trusting a freshly downloaded manifest.
    // https://github.com/utmapp/UTM/releases/tag/v5.0.9-2
    static func verifyUTM(_ localFile: URL?, se: Bool) async throws {
        let name = se ? "UTM-SE" : "UTM-Remote"
        let link = URL(string: "https://github.com/utmapp/UTM/releases/download/v5.0.9-2/\(name).ipa")!
        let id = "com.utmapp." + name
        let hash = se ? "cb640d26b6edf710ef2469c05d88b3a19225ff3a3169fa7a966bd2031fe10330"
                      : "1b0911ebb7675312518c6e592a9d8d478688f893b5d500125ed2d5d434f69c0b"
        let guest = try await Package.prepare(source: localFile ?? link, bundleID: id, sha256: hash)
        defer { Package.cleanup(guest.file) }
        let size = try guest.file.resourceValues(forKeys: [.fileSizeKey]).fileSize
        precondition(guest.id == id && guest.version == "5.0.9" && size == (se ? 237_418_770 : 37_685_697))
        precondition(Package.nativeReason(for: id) == nil)
        precondition(Package.publicHandoff(guest.file) == nil)
        let handoff = Package.publicHandoff(link)!
        precondition(URLComponents(url: handoff, resolvingAgainstBaseURL: false)?.queryItems ==
            [URLQueryItem(name: "url", value: link.absoluteString)])
        // The Files route must use a separate private copy, even for a previously checked IPA.
        let copy = try await Package.prepare(source: guest.file)
        precondition(copy.file != guest.file && copy.id == id && copy.version == guest.version)
        try reject(.mismatch) { _ = try Package.inspect(copy.file, expectedID: "org.example.other", sha256: hash) }
        try reject(.mismatch) { _ = try Package.inspect(copy.file, expectedID: id, sha256: String(repeating: "0", count: 64)) }
        try reject(.release) { _ = try Package.inspect(copy.file, expectedID: id, sha256: hash, host: true) }
        Package.cleanup(copy.file)
        precondition(!FileManager.default.fileExists(atPath: copy.file.path))
        precondition(FileManager.default.fileExists(atPath: guest.file.path))
        if let localFile { precondition(FileManager.default.fileExists(atPath: localFile.path)) }
        let mode = localFile == nil ? "public HTTPS" : "local"
        print("Verified \(name) \(guest.version) \(mode) import, Files copy, handoff, rejection and cleanup.")
        print("Package passed guest preflight. No signing, registration, installation or launch attempted.")
    }

    @MainActor static func main() async throws {
        try verifyShortcuts()
        let file = try archive()
        let digest = SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
        let app = try Package.inspect(file, expectedID: "example.music", sha256: digest)
        precondition(app.name == "Music")
        let copy = try await Package.prepare(source: file)
        precondition(copy.file != file && copy.id == app.id)
        Package.cleanup(copy.file)
        Package.cleanup(file)
        precondition(!FileManager.default.fileExists(atPath: copy.file.path))
        precondition(FileManager.default.fileExists(atPath: file.path))
        try reject(.mismatch) { _ = try Package.inspect(file, expectedID: "other", sha256: nil) }
        try reject(.mismatch) { _ = try Package.inspect(file, expectedID: nil, sha256: String(repeating: "a", count: 64)) }
        for id in ["com.omega.locsim", "com.omega.locsim.OMEGATEST1"] {
            try reject(.locSim) { _ = try Package.inspect(archive(id: id), expectedID: nil, sha256: nil) }
        }
        for id in ["com.omega.store", "com.SideStore.SideStore", Package.hostID, "com.omega.store.OMEGATEST1"] {
            try reject(.unsupported) { _ = try Package.inspect(archive(id: id), expectedID: nil, sha256: nil) }
        }
        for path in ["Payload/Music.app/PlugIns/VPN.appex/Info.plist", "Payload/Music.app/Watch/App.app/Info.plist"] {
            try reject(.unsupported) { _ = try Package.inspect(archive(extra: path), expectedID: nil, sha256: nil) }
        }
        for path in ["Payload/Music.app/cert.p12", "Payload/Music.app/file.mobiledevicepairing"] {
            try reject(.sensitive) { _ = try Package.inspect(archive(extra: path), expectedID: nil, sha256: nil) }
        }
        for mode in ["voip", "location", "remote-notification"] {
            try reject(.unsupported) { _ = try Package.inspect(archive(mode: mode), expectedID: nil, sha256: nil) }
        }
        for path in ["Payload/Other.app/Info.plist", "Payload/../file"] {
            try reject(.invalid) { _ = try Package.inspect(archive(extra: path), expectedID: nil, sha256: nil) }
        }
        for url in ["https://a:b@example.org/example.ipa", "http://example.org/app.ipa", "file:///private/guest.ipa"] {
            precondition(!Package.usable(URL(string: url)!))
        }
        let publicURL = URL(string: "https://example.org/One+Two%20%26%20More.ipa")!
        let handoff = Package.publicHandoff(publicURL)!
        precondition(handoff.scheme == "livecontainer" && handoff.host == "install")
        precondition(URLComponents(url: handoff, resolvingAgainstBaseURL: false)?.queryItems ==
            [URLQueryItem(name: "url", value: publicURL.absoluteString)])
        for url in ["https://example.org/app.ipa?token=private", "https://foo:bar@example.org/app.ipa",
                    "https://example.org/app.ipa#private", "https://127.0.0.1/app.ipa",
                    "https://example.org/other.txt", "http://example.org/app.ipa", "file:///private/app.ipa"] {
            precondition(Package.publicHandoff(URL(string: url)!) == nil)
        }
        let manifest: [String: Any] = ["tag_name": "nightly", "draft": false, "assets": [
            ["name": "LiveContainer.ipa", "browser_download_url": Package.binaryURL.absoluteString,
             "digest": "sha256:" + digest, "size": 1024]]]
        let data = try JSONSerialization.data(withJSONObject: manifest)
        _ = try Package.release(data)
        let text = String(decoding: data, as: UTF8.self)
        for edit in [("github.com", "example.invalid"), ("sha256:", "bad:"), ("nightly", "different")] {
            let wrong = text.replacingOccurrences(of: edit.0, with: edit.1)
            try reject(.release) { _ = try Package.release(Data(wrong.utf8)) }
        }
        print("Guest identity, file retention, compatibility, private data, archive and release checks passed.")
        if let flag = CommandLine.arguments.dropFirst(2).first, ["--utm-remote", "--utm-se"].contains(flag) {
            let args = CommandLine.arguments.dropFirst(3)
            guard args.count == 1, let source = args.first else {
                print("Supply an absolute path to the matching IPA or the word download.")
                exit(2)
            }
            try await verifyUTM(source == "download" ? nil : URL(fileURLWithPath: source), se: flag == "--utm-se")
        } else if CommandLine.arguments.dropFirst(2).first == "--official-download" {
            let host = try await Package.prepare(source: nil)
            defer { Package.cleanup(host.file) }
            print("Downloaded and verified official standalone LiveContainer \(host.version).")
        } else if CommandLine.arguments.count == 4 {
            let release = try Package.release(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
            let host = try Package.inspect(URL(fileURLWithPath: CommandLine.arguments[3]), expectedID: Package.hostID,
                                            sha256: release.digest.map { String($0.dropFirst(7)) }, host: true)
            print("Verified official standalone LiveContainer \(host.version).")
        }
    }
}
