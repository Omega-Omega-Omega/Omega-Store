//
//  CertificateExporter.swift
//  SideStore
//
//  Created by Magesh K on 2026-07-03.
//  Copyright © 2026 SideStore. All rights reserved.
//

@preconcurrency import UIKit
import SideSign

enum CertificateExporter {
    
    static func sharePublicCertAsDER(_ cert: ALTX509Certificate, onShare: ((URL) -> Void)? = nil, onError: @escaping (String) -> Void) {
        guard let data = cert.data else { onError("Public certificate data is missing."); return }
        share(data: getDERData(from: data) ?? data, filename: (cert.machineName ?? cert.name) + ".der", onShare: onShare, onError: onError)
    }
    
    static func sharePublicCertAsPEM(_ cert: ALTX509Certificate, onShare: ((URL) -> Void)? = nil, onError: @escaping (String) -> Void) {
        guard let data = cert.data else { onError("Public certificate data is missing."); return }
        share(data: data, filename: (cert.machineName ?? cert.name) + ".pem", onShare: onShare, onError: onError)
    }
    
    static func copyPublicCertAsPEM(_ cert: ALTX509Certificate, onError: @escaping (String) -> Void) {
        #if !os(tvOS)
        guard let data = cert.data else { onError("Public certificate data is missing."); return }
        UIPasteboard.general.string = String(data: data, encoding: .utf8) ?? data.base64EncodedString()
        #endif
    }
    
    static func shareP12(_: ALTCertificate, password _: String, onShare _: ((URL) -> Void)? = nil, onError: @escaping (String) -> Void) {
        // CodeSignKit d0c6771 ignores the password and puts a plaintext KeyBag
        // inside a Data container. Refuse before even constructing the archive.
        // A password-protected integrity check alone would not encrypt the key.
        onError(NSLocalizedString("This version can’t encrypt a .p12 file. Nothing was saved or shared. If your signing identity is on a Mac, use Keychain Access to export it with a password.", comment: "Unsafe certificate export blocked"))
    }
    
    private static func share(data: Data, filename: String, onShare: ((URL) -> Void)? = nil, onError: @escaping (String) -> Void) {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try data.write(to: tempURL)
        } catch {
            onError("Failed to write temp export file: " + error.localizedDescription)
            return
        }
        if let onShare = onShare {
            DispatchQueue.main.async {
                onShare(tempURL)
            }
            return
        }
        guard let rootVC = UIApplication.shared.topViewController() else { return }
        #if !os(tvOS)
        let activityVC = UIActivityViewController(activityItems: [tempURL], applicationActivities: nil)
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = rootVC.view
            popover.sourceRect = rootVC.view.bounds
        }
        rootVC.present(activityVC, animated: true)
        #else
        TVWebFileTransferManager.shared.startExport(fileURL: tempURL, title: "Export Public Certificate", presentingVC: rootVC)
        #endif
    }
}
