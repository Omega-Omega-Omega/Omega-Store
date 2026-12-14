//
//  FileImportHandler.swift
//  SideStore
//
//  Created by Magesh K on 20/09/26.
//  Copyright © 2026 SideStore. All rights reserved.
//

import UIKit
import MinimuxerCommon

@MainActor
public final class FileImportHandler {
    public static let shared = FileImportHandler()

    private var pendingImportIPAURL: URL?

    private init() {
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.flushPendingImport()
        }
    }

    private func flushPendingImport() {
        guard let url = pendingImportIPAURL else { return }
        pendingImportIPAURL = nil
        NotificationCenter.default.post(
            name: AppDelegate.importAppDeepLinkNotification,
            object: nil,
            userInfo: [AppDelegate.importAppDeepLinkURLKey: url]
        )
    }

    @discardableResult
    public func handle(fileURL: URL) -> Bool {
        let isSecured = fileURL.startAccessingSecurityScopedResource()
        defer {
            if isSecured {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }

        let ext = fileURL.pathExtension.lowercased()
        if ext == "ipa" {
            return handleIPAImport(fileURL: fileURL)
        } else if AppConstants.Pairing.supportedExtensions.contains(ext) {
            return handlePairingFileImport(fileURL: fileURL)
        }

        debugLog("[FileImportHandler] Unsupported file extension: \(ext)")
        return false
    }

    private func handleIPAImport(fileURL: URL) -> Bool {
        let temporaryDirectory = FileManager.default.uniqueTemporaryURL()
        do {
            try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true, attributes: nil)
        } catch {
            debugLog("[FileImportHandler] Failed to create temp directory for imported IPA: \(error)")
            return false
        }

        let ipa = temporaryDirectory.appendingPathComponent(fileURL.lastPathComponent)
        do {
            try FileManager.default.copyItem(at: fileURL, to: ipa)
        } catch {
            debugLog("[FileImportHandler] Failed to copy imported IPA: \(error)")
            return false
        }

        if UIApplication.shared.applicationState == .active {
            NotificationCenter.default.post(
                name: AppDelegate.importAppDeepLinkNotification,
                object: nil,
                userInfo: [AppDelegate.importAppDeepLinkURLKey: ipa]
            )
        } else {
            self.pendingImportIPAURL = ipa
        }
        return true
    }

    private func handlePairingFileImport(fileURL: URL) -> Bool {
        guard let presenter = UIApplication.shared.topViewController() else { return false }
        let manager = PairingFileManager.shared
        do {
            // Snapshot the content while the file's security scope is open.
            let (content, file) = try manager.inspectPairingFile(from: fileURL)
            let replace = manager.hasPairingFile(for: file.mode)
            let alert = UIAlertController(title: replace ? "Replace pairing file?" : "Import pairing file?",
                message: "Only use a file you created for this device.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: replace ? "Replace" : "Import", style: replace ? .destructive : .default) { [weak presenter] _ in
                do {
                    let saved = try manager.savePairingFile(contents: content, preferred: file.mode)
                    manager.persistedActiveProtocol = saved.mode
                    if let presenter { ToastView(text: "Pairing file imported", detailText: nil).show(in: presenter) }
                } catch {
                    if let presenter { ToastView(text: "Could not save pairing file", detailText: nil).show(in: presenter) }
                }
            })
            presenter.present(alert, animated: true)
            return true
        } catch {
            ToastView(text: "Invalid pairing file", detailText: nil).show(in: presenter)
            return false
        }
    }
}
