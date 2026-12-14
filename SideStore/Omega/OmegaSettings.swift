import SwiftUI
import UserNotifications

struct OmegaSettings: View {
    @ObservedObject var library: OmegaLibrary
    @AppStorage("isInstallConfirmationEnabled") private var confirmation = true
    var body: some View {
        NavigationView {
            List {
                Section {
                    SwiftUI.Button { library.perform(.setup) } label: {
                        HStack(spacing: 14) {
                            Image("OmegaBadge").resizable().frame(width: 58,height: 58)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Omega Store").font(.title3.bold())
                                Text(library.setupTitle).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                        }.padding(.vertical, 4)
                    }.buttonStyle(.plain)
                }
                Section {
                    NavigationLink { HealthCheckView() } label: { Label("Connection Diagnostics", systemImage: "waveform.path.ecg") }
                    NavigationLink { PairingFileManagementView() } label: { Label("Pairing Files", systemImage: "link") }
                    NavigationLink { AnisetteServersView() } label: { Label("Anisette Servers", systemImage: "network") }
                } header: { Text("Connection") }
                Section {
                    NavigationLink { OmegaRenewalSettings() } label: { Label("Renewal & Updates", systemImage: "arrow.triangle.2.circlepath") }
                    SwiftUI.Button { library.perform(.liveContainer) } label: { Label("LiveContainer", systemImage: "square.stack.3d.up") }
                    NavigationLink { OmegaSigningView() } label: { Label("App Signing & Entitlements", systemImage: "checkmark.seal") }
                    SwiftUI.Button { library.perform(.refresh) } label: { Label("Refresh All", systemImage: "arrow.clockwise") }
                } header: { Text("Signing") } footer: {
                    Text("iOS decides when background tasks can run. Use Refresh All before your apps expire.")
                }
                Section {
                    Toggle(isOn: $confirmation) { Label("Confirm Installs", systemImage: "checkmark.shield") }
                    NavigationLink { UserCustomizationsView() } label: { Label("Installation Options", systemImage: "slider.horizontal.3") }
                    NavigationLink { BackupAndRestoreView() } label: { Label("Backup & Restore", systemImage: "externaldrive") }
                    SwiftUI.Button { library.perform(.advanced) } label: { Label("Account & Advanced Settings", systemImage: "gearshape.2") }
                } footer: {
                    Text("Omega Store " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0") + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1") + ")")
                }
            }
            .navigationTitle("Settings")
            .onAppear { library.reload() }
        }.navigationViewStyle(.stack)
    }
}
