import Foundation

/// External links can preview a web-hosted source or IPA. Local file imports
/// are handled separately through the security-scoped Files integration.
enum OmegaLinks {
    static func remoteTarget(_ components: URLComponents) -> URL? {
        let values = (components.queryItems ?? []).filter { $0.name.lowercased() == "url" }
        guard values.count == 1, let raw = values.first?.value,
              let target = URLComponents(string: raw),
              ["https", "http"].contains(target.scheme?.lowercased() ?? ""),
              let host = target.host, !host.isEmpty, target.user == nil, target.password == nil else { return nil }
        return target.url
    }
}
