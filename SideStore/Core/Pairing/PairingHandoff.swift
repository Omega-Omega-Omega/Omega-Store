// Omega Loader and older installers use the same combined XML handoff.
// Split the record by protocol before starting minimuxer.
import Foundation
import MinimuxerCommon

struct PairingHandoff {
    let combined: URL
    let remote: URL
    let lockdown: URL
    let supportsRemote: Bool

    private var modes: [PairingProtocol] {
        supportsRemote ? [.rppairing, .lockdown] : [.lockdown]
    }

    func parseForImport(_ content: String, preferred: PairingProtocol?) throws -> any PairingFile {
        if let preferred, modes.contains(preferred),
           let record = try? PairingFileParser.parse(content: content, preferred: preferred) {
            return record
        }
        // A loader file can contain both records. Choose the most capable supported mode.
        for mode in modes {
            if let record = try? PairingFileParser.parse(content: content, preferred: mode) {
                return record
            }
        }
        // Keep the parser's useful error for an invalid or incomplete file.
        return try PairingFileParser.parse(content: content, preferred: modes[0])
    }

    func save(_ record: any PairingFile) throws {
        var destination = record.mode == .rppairing ? remote : lockdown
        // Never delete the previous working file before successfully replacing it.
        try record.rawData.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var metadata = URLResourceValues()
        metadata.isExcludedFromBackup = true
        try destination.setResourceValues(metadata)
    }

    /// Accept a new combined handoff or recover an install that supplied split files only.
    func migrate(preferred: PairingProtocol?, current: PairingProtocol?) throws -> PairingProtocol? {
        let fm = FileManager.default
        if fm.fileExists(atPath: combined.path) {
            let content = try String(contentsOf: combined, encoding: .utf8)
            let selected = try parseForImport(content, preferred: preferred)
            for mode in modes where mode != selected.mode {
                if let alternate = try? PairingFileParser.parse(content: content, preferred: mode) {
                    try save(alternate)
                }
            }
            try save(selected)
            // If any write or validation failed, the original remains available on retry.
            try fm.removeItem(at: combined)
            return selected.mode
        }

        for mode in [preferred, current].compactMap({ $0 }) + modes where modes.contains(mode) {
            let url = mode == .rppairing ? remote : lockdown
            guard let content = try? String(contentsOf: url, encoding: .utf8),
                  let record = try? PairingFileParser.parse(content: content, preferred: mode) else { continue }
            // Older loaders wrote a combined record to each named file.
            if (try? PairingFileParser.parse(content: content)) == nil {
                try save(record)
            }
            return mode
        }
        return nil
    }
}
