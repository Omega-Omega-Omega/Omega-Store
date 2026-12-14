import SwiftUI
import Minimuxer
import AnisetteKit

/// A single, resumable checklist. Files and identity are always read from the
/// same services used for signing. A visible VPN interface alone is not proof.
struct OnboardingView: View {
    var onFinish: (() -> Void)? = nil
    var onInstallLocSim: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var paired = false
    @State private var account = false
    @State private var tunnel = false
    @State private var hasVPN = false
    @State private var verified = false
    @State private var checking = false
    @State private var probing = false
    @State private var refreshing = false
    @State private var freshUntil: Date?
    @State private var started = false
    @AppStorage(OmegaVerification.setting) private var useLoader = false
    @State private var askingService = false
    @State private var preparingAccount = false
    @State private var preparationResult: String?
    @State private var foregroundProbe: Task<Void, Never>?
    @State private var signingIdentity = false
    @State private var signingIn = false
    @State private var importing = false
    @State private var replacing = false
    @State private var problem: String?
    private let vpn = URL(string: "localdevvpn://enable?scheme=omegastore")!
    private let download = URL(string: "https://apps.apple.com/app/localdevvpn/id6755608044")!

    var body: some View {
        NavigationView {
            List {
                Section {
                    VStack(spacing: 12) {
                        Image("OmegaBadge").resizable().frame(width: 78,height: 78)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).accessibilityHidden(true)
                        Text("Set up Omega Store").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text("Install and refresh apps on this device. Use the Apple Account that signed this copy of Omega Store.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }.multilineTextAlignment(.center).frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
                if signingIdentity && account {
                    Label("Ready to Sign", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                }
                Section {
                    status("Device pairing", verified ? "Device connection verified" : paired ? "Pairing file found" : "No pairing file found", paired)
                    SwiftUI.Button(paired ? "Replace Pairing File…" : "Import Pairing File…") {
                        if paired { replacing = true } else { importing = true }
                    }.accessibilityIdentifier("omega.pair")
                    if !paired {
                        NavigationLink("Wireless Pairing") { WirelessPairView() }
                    }
                } footer: {
                    Text(paired ? "Keep this file private. Check the connection below to verify it." : "Omega Loader copies your pairing file during installation. You can also import a saved file or try wireless pairing, then import the resulting file from Files.")
                }
                Section {
                    status("Local VPN", verified ? "Device services available" : tunnel ? "Tunnel detected" : "Connect on Wi-Fi", tunnel || verified)
                    if verified {
                        Text("Keep the local VPN on during installs and refreshes.").foregroundStyle(.secondary)
                    } else if hasVPN {
                        SwiftUI.Button("Connect LocalDevVPN") {
                            UIApplication.shared.open(vpn, options: [:]) { opened in
                                if !opened { problem = "Open LocalDevVPN and turn on the tunnel, then return here." }
                            }
                        }
                    } else {
                        Link("Get LocalDevVPN", destination: download)
                    }
                } footer: {
                    Text("The local VPN lets Omega Store reach device services. Return here after turning it on.")
                }
                Section {
                    status("Apple Account", account ? "Signed in" : "Required for signing", account)
                    if !account {
                        if preparingAccount { ProgressView("Checking verification service…") }
                        if let preparationResult { Text(preparationResult).font(.footnote).foregroundStyle(.secondary) }
                        SwiftUI.Button { signIn() } label: {
                            if signingIn { ProgressView("Signing In…") } else { Text("Sign In") }
                        }.disabled(signingIn || checking || refreshing || probing || preparingAccount)
                        .accessibilityIdentifier("omega.signin")
                    }
                    if account && !signingIdentity {
                        Text("Your Store can renew its profile. For new apps, reuse your development certificate or check the team for a signing key.").font(.footnote).foregroundStyle(.secondary)
                        OmegaImportIdentityButton {
                            reload()
                            saveCheck("signing")
                            if paired { verify(automatic: true) }
                        }.disabled(signingIn || refreshing)
                        SwiftUI.Button("Set Up Signing") { setUpSigning() }.disabled(signingIn || refreshing)
                    }
                    if useLoader {
                        Label(OmegaVerification.host, systemImage: "network").font(.footnote)
                        SwiftUI.Button("Use Standard Verification") {
                            useLoader = false
                            preparationResult = nil
                        }.disabled(preparingAccount || signingIn || refreshing)
                    } else {
                        SwiftUI.Button("Use Loader Verification…") { askingService = true }
                            .disabled(preparingAccount || signingIn || refreshing)
                        NavigationLink("Anisette Servers") { AnisetteServersView() }
                    }
                } footer: {
                    Text(useLoader
                         ? "This service handles verification data for sign-in and refresh. Only Apple receives the Apple Account sign-in request."
                         : "If local verification fails, try the service used by Omega Loader.")
                }
                Section {
                    if let freshUntil {
                        Label("Omega Store refreshed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Text("Expires " + freshUntil.formatted(date: .abbreviated, time: .shortened))
                        if let onInstallLocSim, signingIdentity || OmegaSignedLocSim.available, verified, account {
                            SwiftUI.Button("Install Omega LocSim", action: onInstallLocSim)
                        }
                    } else if verified && account {
                        SwiftUI.Button { refreshStore() } label: {
                            HStack {
                                Spacer()
                                if refreshing { ProgressView().padding(.trailing, 6) }
                                Text(refreshing ? "Refreshing…" : "Refresh Omega Store").font(.headline)
                                Spacer()
                            }
                        }.disabled(refreshing).accessibilityIdentifier("omega.renew")
                    } else {
                        SwiftUI.Button { verify() } label: {
                            HStack {
                                Spacer()
                                if checking || probing { ProgressView().padding(.trailing, 6) }
                                Text(checking || probing ? "Checking…" : "Check Connection").font(.headline)
                                Spacer()
                            }
                        }.disabled(checking || probing || !paired || signingIn).accessibilityIdentifier("omega.verify")
                        if verified {
                            Label("Device connection verified", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    }
                    NavigationLink("Connection Diagnostics") { HealthCheckView() }
                } footer: {
                    Text("After signing in, disconnect the Mac and refresh Omega Store here. Use Refresh All in My Apps before your apps expire.")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    SwiftUI.Button("Done") {
                        UserDefaults.standard.hasCompletedOnboarding = true
                        if let onFinish { onFinish() } else { dismiss() }
                    }.disabled(checking || signingIn || refreshing)
                }
            }
            .onAppear {
                reload()
                guard !started else { return }
                started = true
                saveCheck("ready")
                if paired { verify(automatic: true) }
                if signingIdentity && OmegaSetupCheck.requested &&
                    ProcessInfo.processInfo.arguments.contains("--omega-check-signing") {
                    Task { @MainActor in
                        OmegaSetupCheck.signingCheck = await OmegaSigningCheck.run().rawValue
                        saveCheck("signing-check")
                    }
                }
                if !account && OmegaSetupCheck.requested {
                    prepareAccount(loader: useLoader || ProcessInfo.processInfo.arguments.contains("--omega-verify-loader"))
                }
            }
            // The UIKit host doesn't consistently deliver scenePhase changes.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                guard !signingIn && !refreshing && !importing else { return }
                foregroundProbe?.cancel()
                foregroundProbe = Task { @MainActor in
                    // The tunnel may still be establishing its local route.
                    for delay: UInt64 in [450_000_000, 1_800_000_000, 3_000_000_000] {
                        try? await Task.sleep(nanoseconds: delay)
                        guard !Task.isCancelled, UIApplication.shared.applicationState == .active,
                              !signingIn, !refreshing, !checking, !importing else { return }
                        if probing { continue }
                        if delay > 450_000_000 && verified { return }
                        reload()
                        guard paired else { return }
                        verify(automatic: true)
                    }
                }
            }
            .onDisappear { foregroundProbe?.cancel() }
            .fileImporter(isPresented: $importing, allowedContentTypes: PairingFileManager.supportedContentTypes) { result in
                do {
                    let url = try result.get()
                    let manager = PairingFileManager.shared
                    try manager.importPairingFile(from: url)
                    manager.preferredProtocol = manager.persistedActiveProtocol
                    AppBootManager.shared.needsPairingPrompt = false
                    reload()
                    verify(restart: true)
                } catch where (error as NSError).code == NSUserCancelledError { }
                catch { problem = error.localizedDescription }
            }
            .confirmationDialog("Replace the current pairing file?", isPresented: $replacing, titleVisibility: .visible) {
                SwiftUI.Button("Choose Replacement", role: .destructive) { importing = true }
                SwiftUI.Button("Cancel", role: .cancel) {}
            }
            .alert("Use Loader verification?", isPresented: $askingService) {
                SwiftUI.Button("Cancel", role: .cancel) {}
                SwiftUI.Button("Use Service") { prepareAccount(loader: true) }
            } message: {
                Text("Omega Store will send a separate app-generated ID and verification data to mac-ani.jkcoxson.com. Your Apple Account password and sign-in codes aren’t sent to this service. You can switch back here.")
            }
            .alert("Setup needs attention", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                SwiftUI.Button("OK", role: .cancel) { problem = nil }
            } message: { Text(problem ?? "") }
        }
        .navigationViewStyle(.stack)
        .interactiveDismissDisabled(signingIn || checking || refreshing)
    }

    private func status(_ title: String, _ subtitle: String, _ complete: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: complete ? "checkmark.circle.fill" : "circle")
                .font(.title2).foregroundColor(complete ? .green : .secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 4).accessibilityElement(children:.combine)
    }

    private func reload() {
        paired = PairingFileManager.shared.hasPairingFile()
        account = AuthManager.shared.isAuthenticated
        signingIdentity = OmegaSigningView.ready
        hasVPN = UIApplication.shared.canOpenURL(vpn)
        tunnel = Minimuxer.shared.network.activeInterfaces.contains { $0.name.lowercased().hasPrefix("utun") && $0.ip.hasPrefix("10.7.") }
        verified = false
    }

    private func prepareAccount(loader: Bool) {
        guard !preparingAccount && (loader || UserDefaults.standard.useOnDeviceAnisette) else { return }
        preparingAccount = true
        Task { @MainActor in
            defer { preparingAccount = false; saveCheck("verification") }
            do {
                // No credentials are used. Discard these one-time headers.
                if loader {
                    _ = try await OmegaVerification.shared.fetch()
                    useLoader = true
                    preparationResult = "Loader verification is ready."
                } else {
                    _ = try await OnDeviceAnisetteManager.shared.fetchAnisetteData()
                    preparationResult = "On-device verification is ready."
                }
                OmegaSetupCheck.verification = loader ? "loader-ready" : "ready"
            } catch {
                let code: String
                switch error {
                case AnisetteKit.AnisetteError.adiError(let value, _): code = "ADI " + String(value)
                case AnisetteKit.AnisetteError.httpError(let value, _): code = "HTTP " + String(value)
                case let error as URLError: code = "Network " + String(error.code.rawValue)
                default: code = "Unavailable"
                }
                OmegaSetupCheck.verification = (loader ? "loader " : "local ") + code
                preparationResult = (loader ? "Loader" : "On-device") + " verification failed (" + code + "). This test didn’t use your password."
            }
        }
    }

    private func setUpSigning() {
        guard account && !signingIn && !refreshing else { return }
        signingIn = true
        Task { @MainActor in
            defer {
                signingIn = false
                reload()
                saveCheck("signing")
                if paired { verify(automatic: true) }
            }
            do {
                let team = try await AuthManager.shared.getAuthenticatedTeam()
                guard Bundle.Info.activeBundleIdentifier == "com.omega.store." + team.identifier else {
                    throw StoreProfileRenewal.Failure.team
                }
                let handler = SignInFlowHandler(presentingViewController: UIApplication.shared.topViewController())
                defer { withExtendedLifetime(handler) {} }
                _ = try await CertificateProvisioningFlow(handler: handler, allowRevocation: false).resolveCertificate(for: team)
            } catch is CancellationError { }
            catch OperationError.cancelled { }
            catch { problem = error.localizedDescription }
        }
    }

    private func signIn() {
        signingIn = true
        Task { @MainActor in
            defer {
                signingIn = false
                reload()
                saveCheck("sign-in")
                if paired && account && problem == nil { verify(automatic: true) }
            }
            do {
                _ = try await AuthManager.shared.signIn(presentingViewController: UIApplication.shared.topViewController(),
                                                         skipCertificateProvisioning: !FileManager.default.fileExists(atPath: Bundle.main.certificateURL.path),
                                                         skipResign: true, skipHowTos: true)
            } catch is CancellationError { }
            catch { problem = error.localizedDescription }
        }
    }

    private func saveCheck(_ step: String) {
        OmegaSetupCheck.record(step, connection: verified, signedIn: account)
    }

    private func refreshStore() {
        guard verified, account, !signingIn, !refreshing,
              let store = InstalledApp.fetchAltStore(in: DatabaseManager.shared.viewContext) else { return }
        refreshing = true
        saveCheck("refresh-started")
        Task { @MainActor in
            do {
                let team = try await AuthManager.shared.getAuthenticatedTeam()
                guard store.resignedBundleIdentifier == Bundle.Info.activeBundleIdentifier,
                      Bundle.Info.activeBundleIdentifier == "com.omega.store." + team.identifier else {
                    throw LocSimIdentity.Failure.team
                }
                let prior = store.expirationDate
                let group = RefreshGroup(dbContext: DatabaseManager.shared.persistentContainer.newBackgroundContext())
                group.completionHandler = { results in
                    Task { @MainActor in
                        refreshing = false
                        guard let result = results[StoreApp.altstoreAppID] ?? results.values.first else {
                            problem = "No refresh result was returned. Check My Apps."
                            saveCheck("no-result")
                            return
                        }
                        switch result {
                        case .failure(let error):
                            if !(error is CancellationError) { problem = error.localizedDescription }
                            saveCheck("refresh-failed")
                        case .success(let updated):
                            let date = updated.managedObjectContext?.performAndWait { updated.expirationDate }
                            if let date, date > prior && date > Date() {
                                freshUntil = date
                                saveCheck("renewed")
                            } else {
                                problem = "The expiration date didn’t advance. Check My Apps and try again later."
                                saveCheck("expiry-unchanged")
                            }
                        }
                    }
                }
                AppManager.shared.refresh([store], presentingViewController: UIApplication.shared.topViewController(), group: group)
            } catch {
                refreshing = false
                problem = error.localizedDescription
                saveCheck("refresh-unavailable")
            }
        }
    }

    private func verify(restart: Bool = false, automatic: Bool = false) {
        guard !checking && !probing, let file = PairingFileManager.shared.fetchPairingFile() else { return }
        checking = !automatic
        probing = automatic
        verified = false
        Task { @MainActor in
            defer { checking = false; probing = false; saveCheck("connection") }
            do {
                #if targetEnvironment(simulator)
                problem = "A physical iPhone or iPad is required to verify pairing."
                #else
                if restart || !Minimuxer.shared.core.isPairingFileLoaded {
                    try await AppBootManager.shared.startMinimuxer(pairingFile: file)
                }
                try await ensureMinimuxerReady()
                _ = try await fetchUDID(forceLive: true)
                reload()
                verified = true
                #endif
            } catch {
                if !automatic { problem = error.localizedDescription }
            }
        }
    }
}
