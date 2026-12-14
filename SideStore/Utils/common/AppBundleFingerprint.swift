//
//  AppBundleFingerprint.swift
//  SideStore
//
//  Created by Magesh K on 14/9/26.
//  Copyright © 2026 SideStore. All rights reserved.
//

import Foundation
import CryptoKit

public enum AppBundleFingerprint {
    // Fingerprint actual payloads, including same-size code or resource updates.
    // Bound memory while reading large assets. Never follow a link out of the IPA.
    private static func fileDigest(_ url: URL) throws -> Data {
        let stream = try FileHandle(forReadingFrom: url)
        defer { try? stream.close() }
        var hasher = SHA256()
        while let chunk = try stream.read(upToCount: 512 * 1024), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return Data(hasher.finalize())
    }

    public static func compute(for bundleURL: URL) -> String? {
        func merkleNode(for url: URL) throws -> Data {
            try autoreleasepool {
                let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey]
                let contents = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys))
                var nodeHasher = SHA256()
                for itemURL in contents.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                    let name = itemURL.lastPathComponent

                    if name == "__MACOSX" || name == ".DS_Store" ||
                       name == "_CodeSignature" || name == "embedded.mobileprovision" {
                        continue
                    }

                    let info = try itemURL.resourceValues(forKeys: keys)
                    nodeHasher.update(data: Data(name.utf8))
                    if info.isSymbolicLink == true {
                        let destination = try FileManager.default.destinationOfSymbolicLink(atPath: itemURL.path)
                        nodeHasher.update(data: Data([0, 1]))
                        nodeHasher.update(data: Data(SHA256.hash(data: Data(destination.utf8))))
                    } else if info.isDirectory == true {
                        nodeHasher.update(data: Data([0, 2]))
                        nodeHasher.update(data: try merkleNode(for: itemURL))
                    } else if info.isRegularFile == true {
                        nodeHasher.update(data: Data([0, 3]))
                        nodeHasher.update(data: try fileDigest(itemURL))
                    } else {
                        throw CocoaError(.fileReadUnknown)
                    }
                }
                return Data(nodeHasher.finalize())
            }
        }

        guard let rootDigest = try? merkleNode(for: bundleURL) else { return nil }
        return rootDigest.map { String(format: "%02x", $0) }.joined()
    }
}
