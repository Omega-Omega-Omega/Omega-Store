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
    @Published private(set) var canSign = false
    var perform: (OmegaAction) -> Void = { _ in }

    func reload() {
        let apps = InstalledApp.fetchActiveApps(in: DatabaseManager.shared.viewContext)
        let locSim = apps.first { $0.bundleIdentifier == OmegaCatalog.locSimID }
        installedURL = locSim?.openAppURL
        installedVersion = locSim?.version
        // A widget or extension can expire before its containing app.
        nextExpiration = apps.map { app in
            min(app.expirationDate, app.appExtensions.map(\.expirationDate).min() ?? app.expirationDate)
        }.min()
        paired = PairingFileManager.shared.hasPairingFile()
        signedIn = AuthManager.shared.isAuthenticated
        canSign = signedIn && OmegaSigningView.ready
    }

    var isOriginalBuild: Bool { UserDefaults.standard.legacySideloadedApps?.contains(OmegaCatalog.locSimID) == true }

    var setupTitle: String {
        if !paired { return "Pair This Device" }
        if !signedIn { return "Sign In" }
        if !canSign { return "Set Up Signing" }
        return "Device & Account"
    }

    var setupSubtitle: String {
        if !paired { return "Use Omega Loader or import a pairing file" }
        if !signedIn { return "Use the Apple Account that signed Omega Store" }
        if !canSign { return "Add a signing key to install new apps" }
        return "Check your connection and review pairing"
    }

    var refreshSubtitle: String {
        guard let expiry = nextExpiration, expiry.timeIntervalSince1970 > 0 else { return "Renew your app signatures" }
        if expiry < Date() { return "One or more apps have expired" }
        if Calendar.autoupdatingCurrent.isDateInToday(expiry) {
            return "Next expiration today at " + expiry.formatted(date: .omitted, time: .shortened)
        }
        return "Next expiration " + expiry.formatted(date: .abbreviated, time: .omitted)
    }
}

struct GetButton: View {
    @ObservedObject var library: OmegaLibrary
    var onArtwork = false
    @Environment(\.colorSchemeContrast) private var contrast

    private var title: String {
        // Use the same priority as TabBarController's .get action.
        if library.installedVersion != nil && library.isOriginalBuild { return "Manage" }
        return library.installedURL == nil ? "Get" : "Open"
    }

    var body: some View {
        SwiftUI.Button { library.perform(.get) } label: {
            Group {
                if library.preparing {
                    ProgressView().tint(onArtwork ? Color.white : Color.accentColor)
                } else {
                    Text(title)
                        .font(.headline)
                }
            }
            .frame(minWidth: 52)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .foregroundColor(onArtwork ? .white : (contrast == .increased ? .primary : .accentColor))
            .background(onArtwork ? Color(red: 0.0, green: 0.36, blue: 0.82) : Color(uiColor: .tertiarySystemFill), in: Capsule())
            .frame(minHeight: 44)
        }.buttonStyle(.plain).disabled(library.preparing)
        .accessibilityIdentifier("omega.get")
        .accessibilityLabel(library.preparing ? "Preparing Omega LocSim" : title + " Omega LocSim")
    }
}

struct OmegaToday: View {
    @ObservedObject var library: OmegaLibrary
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.horizontalSizeClass) private var widthClass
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
                if hasColumns {
                    HStack(alignment: .top, spacing: 32) {
                        VStack(alignment: .leading, spacing: 0) {
                            feature
                            libraryActions
                        }.frame(maxWidth: .infinity)
                        deviceActions.frame(maxWidth: .infinity)
                    }
                } else {
                    feature
                    deviceActions
                    libraryActions
                }
            }
            .frame(maxWidth: hasColumns ? 1060 : 640).padding(.horizontal, 20).padding(.bottom, 38)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemBackground))
        .onAppear { library.reload() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in library.reload() }
        .animation(reducedMotion ? nil : .easeInOut(duration: 0.22), value: library.preparing)
    }

    private var hasColumns: Bool { widthClass == .regular && typeSize <= .xLarge }

    private var deviceActions: some View {
        VStack(alignment: .leading, spacing: 0) {
            section("On This Device", top: hasColumns ? 0 : 28)
            action(library.setupTitle, library.setupSubtitle,
                   system: UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone", color: .blue, destination: .setup)
            separator
            action("Import IPA", "Choose a file or enter a link", system: "square.and.arrow.down.fill", color: .indigo, destination: .importIPA)
            separator
            action("LiveContainer", OmegaLiveContainer.isInstalled ? "Import guests or open a shortcut" : "Run compatible apps in one app slot",
                   system: "square.stack.3d.up.fill", color: .purple, destination: .liveContainer)
            separator
            action("Add Source", "Browse apps from a repository", system: "plus.circle.fill", color: .orange, destination: .addSource)
            separator
            action("Refresh All", library.refreshSubtitle, system: "arrow.triangle.2.circlepath", color: .green, destination: .refresh)
        }
    }

    private var libraryActions: some View {
        VStack(alignment: .leading, spacing: 0) {
            section("Library")
            action("My Apps", "Manage installed apps", system: "square.grid.2x2.fill", color: .blue, destination: .library)
            separator
            action("Renewal & Updates", "Update Omega Store and manage alerts",
                   system: "arrow.down.circle.fill", color: .indigo, destination: .renewal)
            separator
            action("Source News", "Updates from your repositories", system: "newspaper.fill", color: .red, destination: .news)
        }
    }

    private var feature: some View {
        VStack(spacing: 0) {
            SwiftUI.Button { library.perform(.detail) } label: {
                ZStack(alignment: .topLeading) {
                    RouteArtwork()
                    if typeSize >= .xxLarge {
                        Color.black.opacity(0.64)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("FEATURED APP").font(.caption.weight(.bold)).tracking(1.2).foregroundColor(Color.white.opacity(0.86))
                        Text(typeSize.isAccessibilitySize ? "Virtual drive" : "Take a\nvirtual drive")
                            .font(typeSize.isAccessibilitySize ? .title2.bold() : .largeTitle.bold())
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(20)
                    .shadow(color: .black.opacity(0.36), radius: 5)
                }
                .frame(maxWidth: .infinity, minHeight: min(coverHeight, 370), alignment: .topLeading)
                .clipped()
                .foregroundColor(.white)
                .multilineTextAlignment(.leading)
            }.buttonStyle(.plain).accessibilityIdentifier("omega.feature")
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    SwiftUI.Button { library.perform(.detail) } label: {
                        HStack(spacing: 11) {
                            if !typeSize.isAccessibilitySize {
                                Image("LocSimIcon").resizable().frame(width: 54, height: 54).accessibilityHidden(true)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Omega LocSim").font(.headline)
                                Text("Plan and simulate routes").font(.footnote).foregroundColor(Color.white.opacity(0.76))
                            }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if typeSize < .xxLarge { GetButton(library: library, onArtwork: true) }
                }
                if typeSize >= .xxLarge { GetButton(library: library, onArtwork: true) }
            }
            .padding(16)
            .background(Color(red: 0.042, green: 0.111, blue: 0.21))
            .foregroundColor(.white)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(opaque ? 0 : 0.13), radius: 12, y: 6)
    }

    private var separator: some View { Divider().padding(.leading, typeSize.isAccessibilitySize ? 0 : 61) }

    private func section(_ title: String, top: CGFloat = 28) -> some View {
        Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader).padding(.top, top).padding(.bottom, 6)
    }

    private func action(_ title: String, _ detail: String, system: String,
                        color: Color, destination: OmegaAction) -> some View {
        SwiftUI.Button { library.perform(destination) } label: {
            HStack(spacing: 13) {
                if !typeSize.isAccessibilitySize {
                    Image(systemName: system)
                        .font(.title3.weight(.semibold)).foregroundStyle(.white).frame(width: 48, height: 48)
                        .background(color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body.weight(.medium))
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if destination != .refresh {
                    Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }.multilineTextAlignment(.leading).contentShape(Rectangle()).padding(.vertical, 11)
        }.buttonStyle(.plain).accessibilityIdentifier("omega.\(destination)")
    }
}

struct LocSimDetail: View {
    @ObservedObject var library: OmegaLibrary
    @Environment(\.dynamicTypeSize) private var typeSize
    private let shots = [("Home", "Map and saved places"), ("Build-route", "A route with stops"),
                         ("Driving", "Simulated drive"), ("Selected-place", "A selected place")]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                HStack(alignment: .center, spacing: 16) {
                    if !typeSize.isAccessibilitySize {
                        Image("LocSimIcon").resizable().frame(width: 100, height: 100).accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Omega LocSim").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text("Maps & Navigation").font(.subheadline).foregroundStyle(.secondary)
                        GetButton(library: library)
                    }.fixedSize(horizontal: false, vertical: true)
                }
                if library.installedVersion == nil {
                    Label("Installs directly on this device. LocSim needs access to system services.", systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    heading("What’s New")
                    Text("Version \(OmegaCatalog.version) · \(OmegaCatalog.personal ? "Personal" : "Public")")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text("Save multi-stop routes, choose an arrival time and simulate a drive with mapped speed limits and traffic lights.")
                }
                Divider()
                heading("Preview")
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
                VStack(alignment: .leading, spacing: 9) {
                    heading("About This Build")
                    Text(OmegaCatalog.personal
                         ? "This personal edition includes on-device pairing. Public releases use an imported pairing file. Both editions share an app identifier."
                         : "This public edition needs an imported pairing file. Installing it over the personal edition replaces its on-device pairing feature.")
                    Text("Requires iOS or iPadOS 17.4 or later. The IPA is included with Omega Store. Connect the local VPN before installing. To update an existing copy, use its original signing team.")
                        .foregroundStyle(.secondary)
                    Link(destination: OmegaCatalog.releases) {
                        Text("View Public Releases").frame(minHeight: 44).contentShape(Rectangle())
                    }
                    if library.installedVersion != nil {
                        SwiftUI.Button { library.perform(.getBundled) } label: {
                            Text("Reinstall Bundled Version").frame(minHeight: 44).contentShape(Rectangle())
                        }.disabled(library.preparing)
                    }
                }
            }
            .frame(maxWidth: 640, alignment: .leading).padding(.horizontal, 20).padding(.bottom, 36)
            .frame(maxWidth: .infinity)
        }
        .onAppear { library.reload() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in library.reload() }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
    }
}
