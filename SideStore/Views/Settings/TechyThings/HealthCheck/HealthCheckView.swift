//
//  HealthCheckView.swift
//  SideStore
//
//  Created by Magesh K on 11/07/26.
//  Copyright © 2026 SideStore. All rights reserved.
//

import SwiftUI
import Minimuxer

struct HealthCheckView: View {
    @StateObject private var viewModel = HealthCheckViewModel()
    
    var body: some View {
        List {
            Section {
                if let result = viewModel.minimuxerReadyResult {
                    switch result {
                    case .success:
                        Label("Device Connected", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    case .failure(let error):
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Connection Needs Attention", systemImage: "exclamationmark.triangle")
                                .font(.headline)
                            Text(recovery(for: error)).font(.subheadline).foregroundStyle(.secondary)
                        }
                        DisclosureGroup("Error Details") {
                            Text(error.localizedDescription).font(.footnote)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    ProgressView("Checking connection…")
                }
            }

            // Section 2: Core Dependencies
            Section(header: Text("Connection Checks")) {
                DependencyRow(
                    title: "Wi-Fi",
                    subtitle: viewModel.networkSatisfied == nil ? "Unknown" : (viewModel.isWifiSatisfied ? "Connected" : "No Connection"),
                    isSatisfied: viewModel.networkSatisfied
                )
                
                if viewModel.connectionMode == .localVPN {
                    DependencyRow(
                        title: "Local VPN",
                        subtitle: viewModel.vpnSatisfied == nil ? "Unknown" : (viewModel.isUTunAvailable ? "Connected" : "Disconnected"),
                        isSatisfied: viewModel.vpnSatisfied
                    )
                    
                    if !viewModel.isRPPairing {
                        if #available(iOS 26.4, *) {
                            DependencyRow(
                                title: "IPSec/IKEv2 Tunnel",
                                subtitle: viewModel.ipsecSatisfied == nil ? "Unknown" : (viewModel.isIKEv2IPSecAvailable ? "Connected" : "Disconnected"),
                                isSatisfied: viewModel.ipsecSatisfied
                            )
                        }
                    }
                }
                
                DependencyRow(
                    title: "Device Reachability",
                    subtitle: viewModel.pingSatisfied == nil ? "Unknown" : (viewModel.isPingSuccessful ? "Reachable" : "Unreachable"),
                    isSatisfied: viewModel.pingSatisfied
                )
                
                DependencyRow(
                    title: "Pairing File",
                    subtitle: viewModel.isPairingFileVerified ? "Verified" : (viewModel.isPairingFileLoaded ? "Loaded, awaiting verification" : "Not loaded"),
                    isSatisfied: viewModel.pairingSatisfied
                )
            }
            
            // Section 3: JIT Dependencies
            Section(header: Text("Optional for JIT")) {
                DependencyRow(
                    title: "Developer Disk Image",
                    subtitle: viewModel.ddiSatisfied == nil ? "Not checked" : (viewModel.isDDIMounted ? "Mounted" : "Not mounted"),
                    isSatisfied: viewModel.ddiSatisfied,
                    isOptional: true
                )
            }
            
            Section {
                DisclosureGroup("Connection Details") {
                    ConfigRow(label: "Mode", value: modeName)
                    if viewModel.connectionMode == .localVPN {
                        ConfigRow(label: "Tunnel IP", value: viewModel.tunnelIfaceIp)
                        ConfigRow(label: "Peer IP", value: viewModel.tunnelPeerIp)
                        ConfigRow(label: "Override IP", value: viewModel.overrideTunnelPeerIp.isEmpty ? nil : viewModel.overrideTunnelPeerIp)
                        ConfigRow(label: "Override", value: viewModel.overrideTunnelPeerEffective ? "Active" : "Inactive")
                    } else if viewModel.connectionMode == .remoteServer {
                        ConfigRow(label: "Server IP", value: viewModel.remoteServerIp.isEmpty ? nil : viewModel.remoteServerIp)
                    }
                    ConfigRow(label: "Protocol", value: viewModel.activeProtocol)
                }
                DisclosureGroup("Network Interfaces") {
                    if viewModel.availableInterfaces.isEmpty {
                        Text("No interfaces detected.").foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.availableInterfaces.filter { $0.type.isVPN }) { iface in
                            InterfaceRow(iface: iface)
                        }
                        ForEach(viewModel.availableInterfaces.filter { !$0.type.isVPN }) { iface in
                            InterfaceRow(iface: iface)
                        }
                    }
                }
            }
        }
        .navigationTitle("Connection Diagnostics")
        #if !os(tvOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            await viewModel.observeMetrics()
        }
    }

    private var modeName: String {
        switch viewModel.connectionMode {
        case .localVPN: return "Local VPN"
        case .remoteServer: return "Remote Server"
        default: return "Not configured"
        }
    }

    private func recovery(for error: MinimuxerError) -> String {
        switch error {
        case .noConnection: return "Connect to Wi-Fi, then return here."
        case .pairingNotLoaded, .invalidPairing:
            return "Check Pairing Files in Settings. Import a valid file for this device if needed."
        case .noVPN, .invalidVPN:
            return "Connect LocalDevVPN on Wi-Fi. If it’s already on, reconnect and return here."
        case .notStarted: return "Finish setting up Omega Store, then reopen the app."
        case .notReachable, .noDevice:
            return viewModel.connectionMode == .remoteServer
                ? "Check the remote server address and connection."
                : "Reconnect the local VPN and check the pairing file for this device."
        default: return error.localizedDescription
        }
    }
}

struct DependencyRow: View {
    let title: String
    let subtitle: String
    let isSatisfied: Bool?
    var isOptional: Bool = false
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.body)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            Spacer()
            if let satisfied = isSatisfied {
                if satisfied {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                        .font(.title3)
                } else if isOptional {
                    Image(systemName: "minus.circle.fill")
                        .foregroundColor(.orange)
                        .font(.title3)
                } else {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.red)
                        .font(.title3)
                }
            } else {
                Image(systemName: "questionmark.circle.fill")
                    .foregroundColor(.gray)
                    .font(.title3)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ConfigRow: View {
    let label: String
    let value: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
            Text(value ?? "Unavailable")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct InterfaceRow: View {
    let iface: LocalInterfaceInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(iface.name) · \(iface.type.rawValue)").font(.headline)
            if !iface.ip.isEmpty, !iface.ip.contains(":") {
                address("IPv4", iface.ip)
            }
            if !iface.subnet.isEmpty {
                address("Subnet", iface.subnet)
            }
            if let ipv6 = iface.ipv6, !ipv6.isEmpty {
                address("IPv6", ipv6)
            } else if iface.ip.contains(":") {
                address("IPv6", iface.ip)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func address(_ title: String, _ value: String) -> some View {
        Text("\(title)  \(value)")
            .font(.system(.footnote, design: .monospaced))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
