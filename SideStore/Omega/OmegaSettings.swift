import SwiftUI

struct OmegaSettings: View {
    @ObservedObject var library: OmegaLibrary
    @AppStorage("isInstallConfirmationEnabled") private var confirmation = true
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var symbolSize: CGFloat = 29

    var body: some View {
        NavigationView {
            List {
                Section {
                    SwiftUI.Button { library.perform(.setup) } label: {
                        HStack(spacing: 14) {
                            if !typeSize.isAccessibilitySize {
                                Image("OmegaBadge").resizable().frame(width: 58, height: 58)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .accessibilityHidden(true)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Omega Store").font(.title3.bold())
                                Text(library.paired && library.canSign ? "Paired and ready to sign" : library.setupTitle)
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }.fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            chevron
                        }
                        .multilineTextAlignment(.leading).padding(.vertical, 4).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Review device pairing, VPN and your Apple Account.")
                    .accessibilityIdentifier("omega.settings.setup")
                }

                Section {
                    NavigationLink { OmegaRenewalSettings() } label: {
                        row("Renewal & Updates", "arrow.triangle.2.circlepath", .blue)
                    }
                    NavigationLink { OmegaSigningView() } label: {
                        row("App Signing & Entitlements", "checkmark.seal.fill", .indigo)
                    }
                    SwiftUI.Button { library.perform(.refresh) } label: {
                        row("Refresh All", "arrow.clockwise", .green)
                            .foregroundStyle(Color.accentColor)
                    }
                } footer: {
                    Text(library.refreshSubtitle)
                }

                Section {
                    destination("LiveContainer", "square.stack.3d.up.fill", .purple, .liveContainer)
                    NavigationLink { UserCustomizationsView() } label: {
                        row("Installation Options", "slider.horizontal.3", .gray)
                    }
                    Toggle(isOn: $confirmation) {
                        row("Confirm Installs", "checkmark.shield.fill", .blue)
                    }
                } header: { Text("Installation") } footer: {
                    if !confirmation {
                        Text("For compatible apps, you’ll still choose between a device install and LiveContainer.")
                    }
                }

                Section {
                    NavigationLink { HealthCheckView() } label: {
                        row("Connection Diagnostics", "waveform.path.ecg", .green)
                    }
                    NavigationLink { PairingFileManagementView() } label: {
                        row("Pairing Files", "link", .blue)
                    }
                    NavigationLink { AnisetteServersView() } label: {
                        row("Anisette Servers", "network", .indigo)
                    }
                } header: { Text("Connection") }

                Section {
                    NavigationLink { BackupAndRestoreView() } label: {
                        row("Backup & Restore", "externaldrive.fill", .teal)
                    }
                    destination("Account & Advanced Settings", "gearshape.fill", .gray, .advanced)
                } footer: {
                    Text("Omega Store " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0") + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1") + ")")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Settings")
            .onAppear { library.reload() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in library.reload() }
        }.navigationViewStyle(.stack)
    }

    private var chevron: some View {
        Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }

    private func destination(_ title: String, _ system: String, _ color: Color, _ target: OmegaAction) -> some View {
        SwiftUI.Button { library.perform(target) } label: {
            HStack {
                row(title, system, color)
                Spacer(minLength: 0)
                chevron
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func row(_ title: String, _ system: String, _ color: Color) -> some View {
        let size = min(max(symbolSize, 29), 38)
        return Label {
            Text(title).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: system).font(.system(size: size * 0.57, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(color, in: RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
                .accessibilityHidden(true)
        }
        .frame(minHeight: 30)
    }
}
