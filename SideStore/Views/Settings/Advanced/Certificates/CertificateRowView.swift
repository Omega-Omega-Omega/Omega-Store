//
//  CertificateRowView.swift
//  SideStore
//
//  Created by Magesh K on 2026-07-03.
//  Copyright © 2026 SideStore. All rights reserved.
//

import SwiftUI
import SideSign

struct CertificateRowView: View {
    let cert: ALTX509Certificate
    @ObservedObject var viewModel: CertificatesViewModel
    
    var onRevoke:     () -> Void
    var onClearKey:   () -> Void
    var onAddKeyBin:  () -> Void
    var onAddKeyText: () -> Void
    var onDelete:     () -> Void
    
    private var hasPrivateKey: Bool { viewModel.hasPrivateKey(for: cert) }
    private var isActive:      Bool { cert.serialNumber == viewModel.activeSerialNumber }
    private var isRemote:      Bool { viewModel.remoteSerials.contains(cert.serialNumber) }
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text((cert.machineName ?? cert.name) + (isRemote ? " (Remote)" : ""))
                    .font(.headline)
                
                let displaySerial = viewModel.displaySerial(for: cert)
                (
                    Text("Serial: ").font(.footnote)
                    + Text(displaySerial).font(.system(.footnote, design: .monospaced))
                )
                .foregroundColor(.secondary)
                
                if let displayIdent = viewModel.displayIdentifier(for: cert) {
                    (
                        Text("ID: ").font(.footnote)
                        + Text(displayIdent).font(.system(.footnote, design: .monospaced))
                    )
                    .foregroundColor(.secondary)
                }
                
                if let brief = getBriefInfo(for: cert.data) {
                    CertBriefInfoView(brief: brief, cert: cert, viewModel: viewModel)
                }
                
                if let displayReq = viewModel.displayRequester(for: cert) {
                    let isHidden = displayReq.contains("•")
                    (
                        Text("Requester: ").font(.footnote)
                        + Text(displayReq).font(isHidden ? .system(.footnote, design: .monospaced) : .footnote)
                    )
                    .foregroundColor(.secondary)
                }
                
                if let createdBy = viewModel.displayCreatedBy(for: cert) {
                    let isHidden = createdBy.contains("•")
                    (
                        Text("Created By: ").font(.footnote)
                        + Text(createdBy).font(isHidden ? .system(.footnote, design: .monospaced) : .footnote)
                    )
                    .foregroundColor(.secondary)
                }
                
                (
                    Text("Keys: ").font(.footnote)
                    + Text(hasPrivateKey ? "public + private" : "public").font(.footnote)
                )
                .foregroundColor(.secondary)
            }
            
            Spacer()
            
            CertTrailingIcons(isActive: isActive, isRemote: isRemote, onRevoke: onRevoke)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .contextMenu {
            let isMasked = viewModel.isSerialMasked(for: cert)
            SwiftUI.Button { toggleReveal() } label: {
                Label(isMasked ? "Reveal Details" : "Hide Details",
                      systemImage: isMasked ? "eye" : "eye.slash")
            }
            if hasPrivateKey && !isActive {
                SwiftUI.Button { viewModel.makeCertificateActive(cert) } label: {
                    Label("Activate", systemImage: "key.fill")
                }
            }
            SwiftUI.Button {
                #if !os(tvOS)
                UIPasteboard.general.string = cert.serialNumber
                #endif
            } label: {
                Label("Copy Serial Number", systemImage: "doc.on.doc")
            }
            PublicCertificateActions(cert: cert, viewModel: viewModel)
            if hasPrivateKey {
                SwiftUI.Button(role: .destructive) { onClearKey() } label: {
                    Label("Clear Private Key", systemImage: "key.slash")
                }
            } else {
                SwiftUI.Button { onAddKeyText() } label: {
                    Label("Add Private Key from Text", systemImage: "square.and.pencil")
                }
                SwiftUI.Button { onAddKeyBin() } label: {
                    Label("Import Private Key", systemImage: "doc.badge.plus")
                }
            }
            if isRemote {
                SwiftUI.Button(role: .destructive) { onRevoke() } label: {
                    Label("Revoke", systemImage: "xmark.circle")
                }
            }
            if viewModel.isCertificateLocallyCached(cert) {
                SwiftUI.Button(role: .destructive) { onDelete() } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }
    
    private func toggleReveal() {
        if viewModel.revealedSerials.contains(cert.serialNumber) { viewModel.revealedSerials.remove(cert.serialNumber) }
        else { viewModel.revealedSerials.insert(cert.serialNumber) }
    }
}

private struct CertBriefInfoView: View {
    let brief: CertificateBriefInfo
    let cert: ALTX509Certificate
    @ObservedObject var viewModel: CertificatesViewModel
    
    var body: some View {
        let displayType      = viewModel.displayBriefType(for: brief, cert: cert)
        let displayValidity  = viewModel.displayBriefValidity(for: brief, cert: cert)
        let isTypeHidden     = displayType.contains("•")
        let isValidityHidden = displayValidity.contains("•")
        Group {
            (
                Text("Type: ").font(.footnote)
                + Text(displayType).font(isTypeHidden ? .system(.footnote, design: .monospaced) : .footnote)
            )
            .foregroundColor(.secondary)
            if let typeName = viewModel.displayCertificateTypeName(for: cert) {
                let isTypeNameHidden = typeName.contains("•")
                (
                    Text("Type Name: ").font(.footnote)
                    + Text(typeName).font(isTypeNameHidden ? .system(.footnote, design: .monospaced) : .footnote)
                )
                .foregroundColor(.secondary)
            }
            (
                Text("Validity: ").font(.footnote)
                + Text(displayValidity).font(isValidityHidden ? .system(.footnote, design: .monospaced) : .footnote)
            )
            .foregroundColor(.secondary)
        }
    }
}

private struct CertTrailingIcons: View {
    let isActive: Bool
    let isRemote: Bool
    var onRevoke: () -> Void
    
    var body: some View {
        HStack(spacing: 8) {
            if isActive {
                Image(systemName: "checkmark.circle.fill").foregroundColor(.green).font(.title3)
            } else if isRemote {
                SwiftUI.Button { onRevoke() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.red).font(.title3)
                }
                .buttonStyle(.plain)
            }
            Image(systemName: "chevron.right").foregroundColor(Color(.tertiaryLabel)).font(.footnote)
        }
    }
}

private struct AdaptiveMenu<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: () -> Content
    
    var body: some View {
        #if !os(tvOS)
        Menu {
            content()
        } label: {
            Label(title, systemImage: systemImage)
        }
        #else
        content()
        #endif
    }
}

private struct PublicCertificateActions: View {
    let cert: ALTX509Certificate
    @ObservedObject var viewModel: CertificatesViewModel

    var body: some View {
        #if !os(tvOS)
        SwiftUI.Button {
            CertificateExporter.copyPublicCertAsPEM(cert) { viewModel.errorMessage = $0 }
        } label: {
            Label("Copy Public Certificate", systemImage: "doc.on.doc")
        }
        #endif
        AdaptiveMenu(title: "Export Public Certificate", systemImage: "square.and.arrow.up") {
            SwiftUI.Button {
                CertificateExporter.sharePublicCertAsDER(cert, onShare: { viewModel.shareURL = $0 }) {
                    viewModel.errorMessage = $0
                }
            } label: {
                Label("Public Certificate (.der)", systemImage: "doc.text")
            }
            SwiftUI.Button {
                CertificateExporter.sharePublicCertAsPEM(cert, onShare: { viewModel.shareURL = $0 }) {
                    viewModel.errorMessage = $0
                }
            } label: {
                Label("Public Certificate (.pem)", systemImage: "doc.text")
            }
        }
    }
}
