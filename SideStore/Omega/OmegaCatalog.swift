import Foundation
import CryptoKit

/// Only hash-pinned, locally bundled releases appear on Today. User-added URLs
/// and sources use the normal source preview, permission and signing flow.
enum OmegaCatalog {
    static let locSimID = "com.omega.locsim"
    static let version = "3.5.0"
    static let releases = URL(string: "https://github.com/Omega-Omega-Omega/Omega-LocSim/releases")!
    static let personal: Bool = {
        guard let file = Bundle.main.url(forResource: "LocSim", withExtension: "edition") else { return false }
        return (try? String(contentsOf: file, encoding: .utf8)) == "personal"
    }()

    enum PackageError: LocalizedError {
        case missing, corrupt
        var errorDescription: String? {
            switch self {
            case .missing: return "The LocSim package is missing. Reinstall Omega Store with Omega Loader."
            case .corrupt: return "The LocSim package failed its integrity check. No app was installed."
            }
        }
    }

    static func stage() throws -> URL {
        guard let source = Bundle.main.url(forResource: "LocSim", withExtension: "omegapackage") else {
            throw PackageError.missing
        }
        let data = try Data(contentsOf: source, options: .mappedIfSafe)
        let expected = personal ? "d9486300d22d46a48c1ab2de183f58798d68a5149171fc921333af5d852ccf92"
                                : "30aa3ec18a76773f5c577152e39711f64c55fd53fb44d8c6a3520674cee26ea0"
        guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == expected else {
            throw PackageError.corrupt
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let ipa = directory.appendingPathComponent("Omega LocSim.ipa")
        do { try data.write(to: ipa, options: .atomic) }
        catch { try? FileManager.default.removeItem(at: directory); throw error }
        return ipa
    }
}
