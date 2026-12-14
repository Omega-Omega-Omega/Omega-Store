import Foundation

/// Only one owner may finish a pending native import. Guest selection keeps
/// the original file until inspection has made its own private copy.
@MainActor final class OmegaLiveChoice {
    private var handlers: (native: () -> Void, cancel: () -> Void)?

    init(native: @escaping () -> Void, cancel: @escaping () -> Void) {
        handlers = (native, cancel)
    }

    func performNative() { finish(native: true) }
    func cancel() { finish(native: false) }

    private func finish(native: Bool) {
        guard let callbacks = handlers else { return }
        handlers = nil
        if native { callbacks.native() } else { callbacks.cancel() }
    }
}

/// LiveContainer creates these links with Add to Home Screen → Copy Launch URL.
/// Reconstruct them from the two allowed values. Never forward a raw pasted URL.
struct OmegaLiveShortcuts {
    enum Issue: String, LocalizedError {
        case invalidName = "Enter a name with 1 to 60 characters."
        case invalidURL = "Paste the launch URL copied from the guest in LiveContainer."
        case duplicateName = "A shortcut already has that name. Choose a different one."
        case duplicateURL = "This guest and container already have a shortcut."
        case missing = "This shortcut has been removed. Refresh the list and try again."
        case storage = "The shortcut list couldn’t be saved on this device."
        var errorDescription: String? { rawValue }
    }

    struct Item: Codable, Identifiable, Equatable {
        let id: UUID
        let name: String
        let url: URL
    }

    private let file: URL
    private(set) var items = [Item]()

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory,
                                                   in: .userDomainMask)[0]
        .appendingPathComponent("OmegaLiveContainer", isDirectory: true)) {
        file = directory.appendingPathComponent("Shortcuts-v1.json")
        reload()
    }

    static func launchURL(_ input: String) -> URL? {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.utf8.count <= 1024, raw.hasPrefix("livecontainer://livecontainer-launch?"),
              raw.unicodeScalars.allSatisfy({ (33...126).contains($0.value) }),
              let source = URLComponents(string: raw), source.scheme == "livecontainer",
              source.host == "livecontainer-launch", source.path.isEmpty, source.port == nil,
              source.fragment == nil, source.user == nil, source.password == nil,
              let fields = source.queryItems, (1...2).contains(fields.count) else { return nil }

        var values = [String: String]()
        for item in fields {
            guard ["bundle-name", "container-folder-name"].contains(item.name),
                  values[item.name] == nil, let value = item.value, (1...255).contains(value.utf8.count),
                  let first = value.first, first.isLetter || first.isNumber,
                  value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }),
                  !value.contains(".."), !value.hasSuffix(".") else { return nil }
            values[item.name] = value
        }
        guard let bundle = values["bundle-name"], bundle.hasSuffix(".app"),
              OmegaLivePackage.nativeReason(for: String(bundle.dropLast(4))) == nil else { return nil }
        var clean = URLComponents()
        clean.scheme = "livecontainer"
        clean.host = "livecontainer-launch"
        var ordered = [URLQueryItem(name: "bundle-name", value: bundle)]
        if let folder = values["container-folder-name"] {
            ordered.append(URLQueryItem(name: "container-folder-name", value: folder))
        }
        clean.queryItems = ordered
        return clean.url
    }

    private func makeItem(_ name: String, _ link: String, id: UUID) throws -> Item {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let hidden = CharacterSet.controlCharacters.union(.newlines).union(.illegalCharacters)
        guard (1...60).contains(label.count), label.utf8.count <= 256,
              label.rangeOfCharacter(from: hidden) == nil else { throw Issue.invalidName }
        guard let url = Self.launchURL(link) else { throw Issue.invalidURL }
        for item in items where item.id != id {
            guard item.url.absoluteString.lowercased() != url.absoluteString.lowercased() else { throw Issue.duplicateURL }
            guard item.name.caseInsensitiveCompare(label) != .orderedSame else { throw Issue.duplicateName }
        }
        return Item(id: id, name: label, url: url)
    }

    mutating func reload() {
        items = []
        guard let bytes = try? Data(contentsOf: file), bytes.count <= 1_048_576,
              let saved = try? JSONDecoder().decode([Item].self, from: bytes) else { return }
        for item in saved where !items.contains(where: { $0.id == item.id }) {
            if let safe = try? makeItem(item.name, item.url.absoluteString, id: item.id) { items.append(safe) }
        }
    }

    mutating func save(_ name: String, link: String, replacing id: UUID? = nil) throws {
        let new = try makeItem(name, link, id: id ?? UUID())
        var updated = items
        if let id {
            guard let index = updated.firstIndex(where: { $0.id == id }) else { throw Issue.missing }
            updated[index] = new
        } else {
            updated.append(new)
        }
        try commit(updated)
    }

    mutating func remove(_ id: UUID) throws {
        guard items.contains(where: { $0.id == id }) else { throw Issue.missing }
        try commit(items.filter { $0.id != id })
    }

    private mutating func commit(_ updated: [Item]) throws {
        do {
            var directory = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            #if os(iOS)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            #endif
            let bytes = try JSONEncoder().encode(updated)
            guard bytes.count <= 1_048_576 else { throw Issue.storage }
            try bytes.write(to: file, options: .atomic)
            items = updated
        } catch { throw Issue.storage }
    }
}

/// A free-team profile limits active *native* apps. The Store's database covers
/// only apps it manages. Other installers can reduce the remaining capacity.
struct OmegaLiveSlots {
    let limit: Int?
    private let tracked: [String: Int]

    init(limit: Int?, active: [(String, Int)]) {
        self.limit = limit.flatMap { $0 > 0 ? $0 : nil }
        tracked = Dictionary(active.map { ($0.0.lowercased(), max(1, $0.1)) }, uniquingKeysWith: max)
    }

    var availableUpperBound: Int? {
        guard let limit, !tracked.isEmpty else { return nil }
        return tracked.values.reduce(limit) { max(0, $0 - $1) }
    }

    func alreadyActive(_ identifier: String?) -> Bool {
        guard let identifier else { return false }
        return tracked[identifier.lowercased()] != nil
    }

    func summary(for id: String?) -> String {
        if alreadyActive(id) {
            return "Already active. Updating this app normally reuses its slot."
        }
        guard let count = availableUpperBound, let limit else {
            return "A new app uses a native slot on a free account. Availability is unknown."
        }
        if count == 0 {
            return "All \(limit) tracked native slots are in use. Review My Apps before adding another app."
        }
        return "Up to \(count) of \(limit) native slots left. Other installers can use slots too."
    }
}
