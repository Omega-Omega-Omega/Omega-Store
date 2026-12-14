import Foundation
import CryptoKit

@main
struct TestCatalog {
    static func main() throws {
        let args = CommandLine.arguments
        let manager = FileManager.default
        if args[1] == "missing" {
            do {
                _ = try OmegaCatalog.stage()
                fatalError("Expected missing package")
            } catch OmegaCatalog.PackageError.missing { return }
        }
        if args[1] == "corrupt" {
            do {
                _ = try OmegaCatalog.stage()
                fatalError("Expected invalid digest")
            } catch OmegaCatalog.PackageError.corrupt { return }
        }
        func parse(_ query: String) -> String? {
            OmegaLinks.remoteTarget(URLComponents(string: "omegastore://source?" + query)!)?.absoluteString
        }
        precondition(parse("url=https%3A%2F%2Fexample.org%2Fapps.json%3Fa%3D1%26b%3D2") == "https://example.org/apps.json?a=1&b=2")
        precondition(parse("URL=http://localhost:9090/example.ipa") == "http://localhost:9090/example.ipa")
        for query in ["", "url=", "url=//example.com", "url=ftp://example.com",
                      "url=file:///private/file.ipa", "url=https://example.org&URL=https://example.net",
                      "url=https://name:pass@example.com", "url=omegastore://source"] {
            precondition(parse(query) == nil)
        }
        print("10 link validation checks passed")
        let original = try Data(contentsOf: URL(fileURLWithPath: args[1]), options: .mappedIfSafe)
        let first = try OmegaCatalog.stage()
        defer { try? manager.removeItem(at: first.deletingLastPathComponent()) }
        let second = try OmegaCatalog.stage()
        defer { try? manager.removeItem(at: second.deletingLastPathComponent()) }
        precondition(first != second && first.pathExtension == "ipa")
        let restored = try Data(contentsOf: second, options: .mappedIfSafe)
        precondition(original == restored)
        print("4 catalog checks passed • missing, invalid, unique staging, payload equality")
    }
}
