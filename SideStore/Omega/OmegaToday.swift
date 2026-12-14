import SwiftUI
import CoreData

enum OmegaAction {
    case detail, get, getBundled, setup, library, addSource, importIPA, liveContainer, renewal, refresh, news, advanced
}

@MainActor
final class OmegaLibrary: ObservableObject {
    @Published var query = ""
    @Published var installedURL: URL?
    @Published var installedVersion: String?
    @Published var nextExpiration: Date?
    @Published var preparing = false
    @Published var paired = false
    @Published var signedIn = false
    var perform: (OmegaAction) -> Void = { _ in }

    func reload() {
        let apps = InstalledApp.fetchActiveApps(in: DatabaseManager.shared.viewContext)
        let locSim = apps.first { $0.bundleIdentifier == OmegaCatalog.locSimID }
        installedURL = locSim?.openAppURL
        installedVersion = locSim?.version
        nextExpiration = apps.map(\.expirationDate).min()
        paired = PairingFileManager.shared.hasPairingFile()
        signedIn = AuthManager.shared.isAuthenticated
    }

    var isOriginalBuild: Bool { UserDefaults.standard.legacySideloadedApps?.contains(OmegaCatalog.locSimID) == true }

    var setupTitle: String {
        if !paired { return "Pair this device" }
        if !signedIn { return "Sign in to install apps" }
        if CertificateManager.shared.activeCertificate == nil { return "Set up app signing" }
        return "Check your connection"
    }

    var refreshSubtitle: String {
        guard let expiry = nextExpiration, expiry.timeIntervalSince1970 > 0 else { return "Renew your app signatures" }
        if expiry < Date() { return "One or more apps have expired" }
        return "Next expiration " + expiry.formatted(date: .abbreviated, time: .omitted)
    }
}

struct GetButton: View {
    @ObservedObject var library: OmegaLibrary
    var onArtwork = false
    var body: some View {
        SwiftUI.Button { library.perform(.get) } label: {
            Group {
                if library.preparing {
                    ProgressView()
                } else {
                    Text(library.installedURL == nil ? "Get" : (library.isOriginalBuild ? "Manage" : "Open"))
                        .font(.headline)
                }
            }
            .frame(minWidth: 52)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .foregroundColor(onArtwork ? Color.white : Color.accentColor)
            .background(onArtwork ? Color.blue : Color(uiColor: .tertiarySystemFill), in: Capsule())
            .frame(minHeight: 44)
        }.buttonStyle(.plain).disabled(library.preparing)
        .accessibilityIdentifier("omega.get")
        .accessibilityLabel(library.installedURL == nil ? "Get Omega LocSim" : (library.isOriginalBuild ? "Manage Omega LocSim" : "Open Omega LocSim"))
    }
}

struct OmegaToday: View {
    @ObservedObject var library: OmegaLibrary
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @ScaledMetric(relativeTo: .body) private var coverHeight: CGFloat = 282

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Date(), format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                }
                .padding(.bottom, 14)
                feature
                section("On this device")
                action(library.setupTitle, library.paired ? "Pairing, VPN and Apple Account" : "Finish setting up Omega Store",
                       system: "iphone.gen3.radiowaves.left.and.right", fallback: "iphone", color: .blue, destination: .setup)
                separator
                action("Import IPA", "From Files or a download link", system: "square.and.arrow.down.fill", color: .indigo, destination: .importIPA)
                separator
                action("LiveContainer", OmegaLiveContainer.isInstalled ? "Open or add a compatible IPA" : "Set up a home for compatible apps", system: "square.stack.3d.up.fill", color: .purple, destination: .liveContainer)
                separator
                action("Add Source", "Browse a repository of apps", system: "plus.circle.fill", color: .orange, destination: .addSource)
                separator
                action("Refresh All", library.refreshSubtitle, system: "arrow.triangle.2.circlepath", color: .green, destination: .refresh)
                section("Omega Apps")
                SwiftUI.Button { library.perform(.detail) } label: {
                    appRow("LocSimIcon", "Omega LocSim", "Route simulator", library.installedVersion ?? OmegaCatalog.version)
                }.buttonStyle(.plain)
                separator
                SwiftUI.Button { library.perform(.library) } label: {
                    appRow("OmegaBadge", "Omega Store", "Manage your apps", Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                }.buttonStyle(.plain)
                separator
                action("Source News", "Updates from your repositories", system: "newspaper.fill", color: .red, destination: .news)
            }
            .frame(maxWidth: 640).padding(.horizontal, 20).padding(.bottom, 38)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemBackground))
        .onAppear { library.reload() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in library.reload() }
        .animation(reducedMotion ? .easeOut(duration: 0.18) : .easeInOut(duration: 0.28), value: library.preparing)
    }

    private var feature: some View {
        VStack(spacing: 0) {
            SwiftUI.Button { library.perform(.detail) } label: {
                ZStack(alignment: .topLeading) {
                    RouteArtwork()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("FEATURED APP").font(.caption.weight(.bold)).tracking(1.2).foregroundColor(Color.white.opacity(0.86))
                        Text("Take a\nvirtual drive").font(.largeTitle.bold()).tracking(-0.8).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(20)
                    .shadow(color: .black.opacity(0.36), radius: 5)
                }
                .frame(maxWidth: .infinity, minHeight: min(coverHeight, 370))
                .clipped()
                .foregroundColor(.white)
                .multilineTextAlignment(.leading)
            }.buttonStyle(.plain).accessibilityIdentifier("omega.feature")
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    SwiftUI.Button { library.perform(.detail) } label: {
                        HStack(spacing: 11) {
                            Image("LocSimIcon").resizable().frame(width: 54, height: 54)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Omega LocSim").font(.headline)
                                Text("Plan and simulate routes").font(.footnote).foregroundColor(Color.white.opacity(0.76))
                            }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if !typeSize.isAccessibilitySize { GetButton(library: library, onArtwork: true) }
                }
                if typeSize.isAccessibilitySize { GetButton(library: library, onArtwork: true) }
            }
            .padding(16)
            .background(Color(red: 0.042, green: 0.111, blue: 0.21))
            .foregroundColor(.white)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(opaque ? 0 : 0.13), radius: 12, y: 6)
    }

    private var separator: some View { Divider().padding(.leading, 61) }

    private func section(_ title: String) -> some View {
        Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader).padding(.top, 28).padding(.bottom, 6)
    }

    private func action(_ title: String, _ detail: String, system: String, fallback: String = "app.fill",
                        color: Color, destination: OmegaAction) -> some View {
        SwiftUI.Button { library.perform(destination) } label: {
            HStack(spacing: 13) {
                Image(systemName: UIImage(systemName: system) != nil ? system : fallback)
                    .font(.title3.weight(.semibold)).foregroundStyle(.white).frame(width: 48, height: 48)
                    .background(LinearGradient(colors: [color.opacity(0.78),color],startPoint:.top,endPoint:.bottom),
                                in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body.weight(.medium))
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }.multilineTextAlignment(.leading).contentShape(Rectangle()).padding(.vertical, 11)
        }.buttonStyle(.plain).accessibilityIdentifier("omega.\(destination)")
    }

    private func appRow(_ icon: String, _ name: String, _ subtitle: String, _ version: String) -> some View {
        HStack(spacing: 13) {
            Image(icon).resizable().frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 11,style:.continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.body.weight(.medium))
                Text("\(subtitle) · \(version)").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
        }.multilineTextAlignment(.leading).contentShape(Rectangle()).padding(.vertical, 11)
    }
}

struct LocSimDetail: View {
    @ObservedObject var library: OmegaLibrary
    private let shots = [("Home","Map and saved places"), ("Build-route","A route with stops"), ("Driving","Simulated drive"), ("Selected-place","A selected place")]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center, spacing: 16) {
                    Image("LocSimIcon").resizable().frame(width: 100, height: 100).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Omega LocSim").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text("Maps & Navigation").font(.subheadline).foregroundStyle(.secondary)
                        GetButton(library: library)
                    }
                }
                Divider()
                Text("What’s New").font(.title2.bold())
                Text("Version \(OmegaCatalog.version) · \(OmegaCatalog.personal ? "Personal" : "Public")").font(.subheadline).foregroundStyle(.secondary)
                Text("Save multi-stop routes, choose an arrival time and simulate a drive with mapped speed limits and traffic lights.")
                Divider()
                Text("Preview").font(.title2.bold())
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(shots, id: \.0) { shot in
                            Image("LocSim-" + shot.0).resizable().scaledToFit().frame(height: 394)
                                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                .accessibilityLabel(shot.1)
                        }
                    }
                }
                Divider()
                Text("About this build").font(.title2.bold())
                Text(OmegaCatalog.personal
                     ? "This private copy includes on-device pairing. Public releases support importing a pairing file. Both use the same app identifier."
                     : "This public copy uses an imported pairing file. Installing it over a personal build replaces its on-device pairing feature.")
                Text("Requires iOS or iPadOS 17.4 or later. The IPA is included with Omega Store. Signing requires a connection. If you installed LocSim with another signer, check the app identifier before replacing it.")
                    .foregroundStyle(.secondary)
                Link("View public releases", destination: OmegaCatalog.releases)
                if library.installedURL != nil {
                    SwiftUI.Button("Reinstall bundled version") { library.perform(.getBundled) }
                }
            }
            .frame(maxWidth: 640, alignment: .leading).padding(.horizontal, 20).padding(.bottom, 36).frame(maxWidth:.infinity)
        }.onAppear { library.reload() }
    }
}
