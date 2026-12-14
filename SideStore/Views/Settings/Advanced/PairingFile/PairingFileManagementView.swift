//
//  PairingFileManagementView.swift
//  SideStore
//
//  Created by Magesh K on 19/09/26.
//  Copyright © 2026 SideStore. All rights reserved.
//

import SwiftUI
import UniformTypeIdentifiers
import MinimuxerCommon

struct PairingFileManagementView: View {
    @StateObject private var viewModel = PairingFileManagementViewModel()

    var body: some View {
        Form {
            Section {
                infoRow("Active Protocol", name(viewModel.activeProtocol))
                infoRow("Preferred Protocol", viewModel.preferredProtocol.map(name) ?? "Automatic")
                if viewModel.preferredProtocol != nil {
                    SwiftUI.Button("Clear Preferred Protocol") { viewModel.clearPreferred() }
                }
            } footer: {
                Text("One valid pairing file is enough to connect. Keep pairing files private.")
            }

            ForEach(viewModel.supportedProtocols, id: \.rawValue) { proto in
                pairingSection(for: proto)
            }

            Section {
                NavigationLink(destination: WirelessPairView()) {
                    Label("Wireless Pairing", systemImage: "antenna.radiowaves.left.and.right")
                }
            }

            Section {
                SwiftUI.Button("Reset Pairing Files", role: .destructive) { viewModel.confirmReset() }
            } footer: {
                Text("Resetting removes all saved pairing files. You’ll need to pair again or import a backup to install and refresh apps.")
            }
        }
        .navigationTitle("Pairing Files")
        #if !os(tvOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                SwiftUI.Button {
                    viewModel.toggleGlobalHide()
                } label: {
                    Image(systemName: viewModel.isGlobalHideActive ? "eye.slash" : "eye")
                }
                .accessibilityLabel(viewModel.isGlobalHideActive ? "Show Identifiers" : "Hide Identifiers")
            }
        }
        .onAppear {
            viewModel.refresh()
        }
        #if !os(tvOS)
        .fileImporter(
            isPresented: $viewModel.showFileImporter,
            allowedContentTypes: viewModel.allowedPairingTypes
        ) { result in
            viewModel.handleImportResult(result)
        }
        #endif
        .alert(item: $viewModel.activeAlert) { alert in
            switch alert {
            case .deleteConfirmation(let proto):
                return Alert(
                    title: Text("Delete Pairing File?"),
                    message: Text("This removes the \(name(proto)) credentials. You may need to pair again before you can install or refresh apps."),
                    primaryButton: .destructive(Text("Delete")) {
                        viewModel.deletePairingFile(for: proto)
                    },
                    secondaryButton: .cancel()
                )
            case .resetConfirmation:
                return Alert(
                    title: Text("Reset Pairing Files?"),
                    message: Text("This removes both Lockdown and Remote Pairing files. Pair again or import a backup, then reopen Omega Store."),
                    primaryButton: .destructive(Text("Delete and Reset")) {
                        viewModel.resetAllPairingFiles()
                    },
                    secondaryButton: .cancel()
                )
            case .resetCompleted:
                return Alert(
                    title: Text("Pairing Files Reset"),
                    message: Text("All pairing files have been reset. Please restart Omega Store."),
                    dismissButton: .default(Text("OK"))
                )
            case .importError(let msg):
                return Alert(
                    title: Text("Import Error"),
                    message: Text(LocalizedStringKey(msg)),
                    dismissButton: .default(Text("OK"))
                )
            }
        }
    }

    private func name(_ proto: PairingProtocol) -> String {
        switch proto {
        case .lockdown: return "Lockdown"
        case .rppairing: return "Remote Pairing"
        case .unknown: return "Not connected"
        }
    }

    private func pairingSection(for proto: PairingProtocol) -> some View {
        let manager = PairingFileManager.shared
        let metadata = manager.metadata(for: proto)
        let fileName = manager.pairingFileURL(for: proto).lastPathComponent
        let parsed = metadata.exists ? manager.fetchPairingFile(for: proto).flatMap {
            try? manager.parse(content: $0, preferred: proto)
        } : nil

        return Section {
            if metadata.exists {
                NavigationLink {
                    PairingFileDetailView(mode: proto)
                } label: {
                    Label(parsed == nil ? "Invalid Pairing File" : "View Pairing File",
                          systemImage: parsed == nil ? "exclamationmark.triangle" : "doc.text")
                }
                .contextMenu { actions(for: proto, valid: parsed != nil) }
                DisclosureGroup("File Details") {
                    infoRow("File Name", fileName)
                    if let remote = parsed as? RPPairingFile {
                        if !remote.identifier.isEmpty {
                            identifierRow("Identifier", remote.identifier, "rp_identifier")
                        }
                        infoRow("Keys", remote.publicKey != nil && remote.privateKey != nil ? "Both present" : "Incomplete")
                    } else if let lockdown = parsed as? LockdownPairingFile {
                        if !lockdown.systemBUID.isEmpty {
                            identifierRow("System BUID", lockdown.systemBUID, "lockdown_sysbuid")
                        }
                        if let id = lockdown.hostID, !id.isEmpty {
                            identifierRow("Host ID", id, "lockdown_hostid")
                        }
                        if !lockdown.udid.isEmpty {
                            identifierRow("Device UDID", lockdown.udid, "lockdown_udid")
                        }
                        if let id = lockdown.wifiMACAddress, !id.isEmpty {
                            identifierRow("Wi-Fi Address", id, "lockdown_wifi")
                        }
                    }
                    infoRow("File Size", ByteCountFormatter.string(fromByteCount: metadata.size, countStyle: .file))
                    if let created = metadata.creationDate {
                        infoRow("Created", created.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let modified = metadata.modificationDate {
                        infoRow("Modified", modified.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                SwiftUI.Menu {
                    actions(for: proto, valid: parsed != nil)
                } label: {
                    Label("Manage Pairing File", systemImage: "ellipsis.circle")
                }
                .disabled(viewModel.isActivating)
                .accessibilityLabel("Manage \(name(proto)) File")
            } else {
                SwiftUI.Button { viewModel.promptImport(for: proto) } label: {
                    Label("Import \(name(proto)) File…", systemImage: "square.and.arrow.down")
                }
                infoRow("File Name", fileName)
            }
        } header: {
            Text(name(proto))
        }
    }

    @ViewBuilder
    private func actions(for proto: PairingProtocol, valid: Bool) -> some View {
        if valid {
            if UserDefaults.standard.isMinimuxerBackendHotswapEnabled && proto != viewModel.activeProtocol {
                SwiftUI.Button {
                    Task { await viewModel.activate(proto: proto) }
                } label: {
                    Label("Activate", systemImage: "bolt.fill")
                }.disabled(viewModel.isActivating)
            }
            if proto == viewModel.preferredProtocol {
                SwiftUI.Button { viewModel.clearPreferred() } label: {
                    Label("Clear Preferred Protocol", systemImage: "star.slash")
                }
            } else {
                SwiftUI.Button { viewModel.setPreferred(proto: proto) } label: {
                    Label("Set as Preferred", systemImage: "star")
                }
            }
        }
        SwiftUI.Button { viewModel.promptImport(for: proto) } label: {
            Label("Replace Pairing File…", systemImage: "square.and.arrow.down")
        }
        SwiftUI.Button(role: .destructive) { viewModel.confirmDelete(for: proto) } label: {
            Label("Delete Pairing File", systemImage: "trash")
        }
    }

    private func identifierRow(_ label: String, _ value: String, _ key: String) -> some View {
        let visible = !viewModel.isGlobalHideActive || viewModel.revealedFieldKeys.contains(key)
        return SwiftUI.Button {
            viewModel.toggleReveal(for: key)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                Text(visible ? value : "••••••••")
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .privacySensitive()
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!viewModel.isGlobalHideActive)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(visible ? value : "Hidden"))
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private func infoRow(_ label: String, _ value: String) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    Text(label)
                    Text(value).foregroundStyle(.secondary)
                }
            } else {
                HStack {
                    Text(label)
                    Spacer()
                    Text(value).multilineTextAlignment(.trailing).foregroundStyle(.secondary)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
