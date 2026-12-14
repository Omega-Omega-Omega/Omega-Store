//
//  PairingFileDetailView.swift
//  SideStore
//
//  Created by Magesh K on 20/09/26.
//  Copyright © 2026 SideStore. All rights reserved.
//

import SwiftUI
import MinimuxerCommon
import CryptoKit

struct PairingFileDetailView: View {
    let mode: PairingProtocol
    
    @State private var rawContent: String
    @State private var isEditing = false
    @State private var editedContent = ""
    @State private var showingInvalidPlistAlert = false
    @State private var invalidPlistMessage = ""
    @State private var hasCopiedContent = false

    init(mode: PairingProtocol) {
        self.mode = mode
        let content = PairingFileManager.shared.fetchPairingFile(for: mode) ?? ""
        _rawContent = State(initialValue: content)
        _editedContent = State(initialValue: content)
    }

    private var fileURL: URL {
        PairingFileManager.shared.pairingFileURL(for: mode)
    }

    private var fileName: String {
        fileURL.lastPathComponent
    }

    private var fileMetadata: PairingFileMetadata {
        PairingFileManager.shared.metadata(for: mode)
    }

    private var isInstalled: Bool {
        fileMetadata.exists && !rawContent.isEmpty
    }

    private var fileSize: Int64 {
        fileMetadata.size
    }

    private var creationDate: Date? {
        fileMetadata.creationDate
    }

    private var modificationDate: Date? {
        fileMetadata.modificationDate
    }

    private var currentSHA256: String {
        let data = Data(rawContent.utf8)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private var titleText: String {
        switch mode {
        case .rppairing:
            return "Remote Pairing File"
        case .lockdown:
            return "Lockdown Pairing File"
        case .unknown:
            return "Pairing File"
        }
    }

    var body: some View {
        Form {
            fileInfoSection
            xmlContentSection
        }
        .navigationTitle(titleText)
        #if !os(tvOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if isEditing {
                    SwiftUI.Button("Cancel") {
                        editedContent = rawContent
                        isEditing = false
                    }
                    SwiftUI.Button("Save") {
                        saveEditedContent()
                    }
                    .font(.headline)
                } else {
                    if !rawContent.isEmpty {
                        SwiftUI.Button {
                            UIPasteboard.general.setItems([["public.utf8-plain-text": rawContent]],
                                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                            hasCopiedContent = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                hasCopiedContent = false
                            }
                        } label: {
                            Image(systemName: hasCopiedContent ? "checkmark" : "doc.on.doc")
                        }
                        .accessibilityLabel(hasCopiedContent ? "Copied" : "Copy XML")

                        SwiftUI.Button("Edit") {
                            requestEnterEditMode()
                        }
                    }
                }
            }
        }
        .alert("Invalid Property List", isPresented: $showingInvalidPlistAlert) {
            SwiftUI.Button("OK", role: .cancel) { }
        } message: {
            Text(invalidPlistMessage)
        }
    }

    private var fileInfoSection: some View {
        Section {
            metadataRow("File Name", fileName)
            metadataRow("Protocol", mode == .rppairing ? "Remote Pairing" : "Lockdown")
            metadataRow("Status", isInstalled ? "Installed" : "Missing")
            if isInstalled {
                metadataRow("Size", ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file))
                if let created = creationDate {
                    metadataRow("Created", created.formatted(date: .abbreviated, time: .shortened))
                }
                if let modified = modificationDate {
                    metadataRow("Modified", modified.formatted(date: .abbreviated, time: .shortened))
                }
            }
        } footer: {
            Text("This file contains private credentials. Copied text stays on this device for up to two minutes.")
        }
    }

    private var xmlContentSection: some View {
        Section {
            if isEditing {
                TextEditor(text: $editedContent)
                    .font(.system(.footnote, design: .monospaced))
                    .disableAutocorrection(true)
                    .textInputAutocapitalization(.never)
                    .frame(minHeight: 380)
                    .privacySensitive()
            } else if !rawContent.isEmpty {
                DisclosureGroup("View XML") {
                    ScrollView([.horizontal, .vertical]) {
                        Text(verbatim: rawContent)
                            .font(.system(.footnote, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 380)
                    .privacySensitive()
                }
            } else {
                Text("No pairing file installed.").foregroundStyle(.secondary)
            }
        } header: {
            Text(isEditing ? "Edit XML" : "Contents")
        } footer: {
            let displayed = isEditing ? editedContent : rawContent
            if !displayed.isEmpty {
                Text("\(displayed.utf8.count) bytes")
            }
        }
    }

    private func metadataRow(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            Text(value).font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func requestEnterEditMode() {
        guard !rawContent.isEmpty else { return }
        let currentHash = currentSHA256
        if UserDefaults.standard.isPairingFileEditSuppressed(forHash: currentHash) {
            editedContent = rawContent
            isEditing = true
            return
        }

        guard let topVC = UIApplication.shared.topViewController() else {
            editedContent = rawContent
            isEditing = true
            return
        }

        let alert = UIAlertController(
            title: NSLocalizedString("Edit Pairing File?", comment: ""),
            message: NSLocalizedString("An invalid file can prevent installs and renewals. Continue only if you have a working backup.", comment: ""),
            preferredStyle: .alert
        )
        let contentVC = PairingFileEditAlertViewController()
        alert.setValue(contentVC, forKey: "contentViewController")

        let cancelAction = UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil)
        let continueAction = UIAlertAction(title: NSLocalizedString("Continue", comment: ""), style: .destructive) { _ in
            if contentVC.isChecked {
                UserDefaults.standard.setPairingFileEditSuppressed(true, forHash: currentHash)
            }
            editedContent = rawContent
            isEditing = true
        }

        alert.addAction(cancelAction)
        alert.addAction(continueAction)
        topVC.present(alert, animated: true)
    }

    private func saveEditedContent() {
        guard let data = editedContent.data(using: .utf8) else {
            invalidPlistMessage = "Could not encode text as UTF-8."
            showingInvalidPlistAlert = true
            return
        }

        do {
            _ = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        } catch {
            invalidPlistMessage = "The property list contains syntax errors: \(error.localizedDescription)"
            showingInvalidPlistAlert = true
            return
        }

        do {
            try PairingFileManager.shared.savePairingFile(contents: editedContent, preferred: mode)
            rawContent = editedContent
            UserDefaults.standard.setPairingFileEditSuppressed(true, forHash: currentSHA256)
            isEditing = false
        } catch {
            invalidPlistMessage = "Failed to save pairing file: \(error.localizedDescription)"
            showingInvalidPlistAlert = true
        }
    }
}
