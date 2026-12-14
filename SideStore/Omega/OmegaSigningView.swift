import SwiftUI
import SideSign

extension Notification.Name {
    static let omegaInstallLocSim = Notification.Name("com.omega.store.installLocSim")
}

/// All new native installs share this entry point. A profile renewal never needs
/// to create an identity. No initiation route can implicitly revoke a certificate.
@MainActor
struct OmegaSigningView: View {
    @State private var usable = false
    @State private var busy = false
    @State private var testing = false
    @State private var signingResult: String?
    @State private var potential: [String] = []
    @State private var grants: [String] = []
    private static var resolving = false

    static var ready: Bool {
        guard AuthManager.shared.isAuthenticated,
              let certificate = CertificateManager.shared.activeCertificate?.certificate,
              !certificate.privateKey.isEmpty, certificate.expiryDate > Date(),
              let profile = try? ALTProvisioningProfile(fileURL: Bundle.main.provisioningProfileURL),
              Bundle.Info.activeBundleIdentifier == OmegaRenewPolicy.base + "." + profile.teamIdentifier else { return false }
        return OmegaIdentityImport.usable(certificate, teamID: profile.teamIdentifier)
    }

    private func load() async {
        usable = Self.ready
        if let team = try? await AuthManager.shared.getAuthenticatedTeam() {
            potential = (team.type.allowedEntitlements ?? []).map(\.rawValue).sorted()
        } else { potential = [] }
        if let profile = try? ALTProvisioningProfile(fileURL: Bundle.main.provisioningProfileURL) {
            grants = profile.entitlements.keys.sorted()
        }
    }

    var body: some View {
        List {
            Section {
                Label(usable ? "Ready to Sign" : "Signing Setup Required",
                      systemImage: usable ? "checkmark.seal.fill" : "checkmark.seal")
                if usable {
                    SwiftUI.Button {
                        testing = true
                        signingResult = nil
                        Task { @MainActor in
                            signingResult = await OmegaSigningCheck.run().message
                            testing = false
                            await load()
                        }
                    } label: {
                        if testing { ProgressView("Checking signatures…") }
                        else { Text("Test On-Device Signing") }
                    }.disabled(testing)
                    if let signingResult {
                        Text(signingResult).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if !usable {
                    SwiftUI.Button {
                        guard let vc = UIApplication.shared.topViewController() else { return }
                        busy = true
                        let done: () -> Void = {
                            busy = false
                            Task { await load() }
                        }
                        Self.prepare(from: vc, cancel: done, then: done)
                    } label: {
                        if busy { ProgressView("Checking certificates…") }
                        else { Text("Set Up Signing") }
                    }.disabled(busy)
                }
                if !usable && AuthManager.shared.isAuthenticated {
                    OmegaImportIdentityButton { Task { await load() } }
                }
                NavigationLink("Certificates") {
                    CertificatesView(presentingViewController: UIApplication.shared.topViewController())
                }
            } footer: {
                Text(usable ? "The test signs temporary copies on this device. It leaves installed apps, certificates and profiles unchanged." : "New apps and Store updates need a signing key on this device. Use an existing certificate or review a new request. Profile renewal can work without a key.")
            }
            if !potential.isEmpty {
                Section {
                    ForEach(potential, id: \.self) { name in Text(name).font(.system(.footnote, design: .monospaced)) }
                } header: { Text("Team capabilities") } footer: {
                    Text("These are possible requests. Each app and extension needs its own approval from Apple.")
                }
            }
            if !grants.isEmpty {
                Section {
                    ForEach(grants, id: \.self) { name in Text(name).font(.system(.footnote, design: .monospaced)) }
                } header: { Text("Store profile permissions") } footer: {
                    Text("These permissions belong to the Store’s embedded profile. Other apps receive only the permissions they request and their profiles allow.")
                }
            }
        }
        .navigationTitle("App Signing & Entitlements")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    static func prepare(from presenter: UIViewController, cancel: @escaping () -> Void, then: @escaping () -> Void) {
        guard !resolving else { cancel(); return }
        resolving = true
        Task { @MainActor in
            defer { resolving = false }
            do {
                // Alert and share sheet actions call back during their dismissals.
                try await Task.sleep(nanoseconds: 420_000_000)
                guard let current = UIApplication.shared.topViewController() ?? (presenter.viewIfLoaded?.window == nil ? nil : presenter),
                      current.viewIfLoaded?.window != nil, !current.isBeingDismissed else { cancel(); return }
                if !AuthManager.shared.isAuthenticated {
                    _ = try await AuthManager.shared.signIn(presentingViewController: current,
                        skipCertificateProvisioning: true, skipResign: true, skipHowTos: true)
                }
                let team = try await AuthManager.shared.getAuthenticatedTeam()
                guard Bundle.Info.activeBundleIdentifier == OmegaRenewPolicy.base + "." + team.identifier else {
                    throw StoreProfileRenewal.Failure.team
                }
                if !ready {
                    let handler = SignInFlowHandler(presentingViewController: UIApplication.shared.topViewController() ?? current)
                    defer { withExtendedLifetime(handler) {} }
                    guard try await CertificateProvisioningFlow(handler: handler, allowRevocation: false)
                        .resolveCertificate(for: team) != nil else { cancel(); return }
                    guard ready else { throw OmegaRenewPolicy.Failure.signing }
                    try await Task.sleep(nanoseconds: 420_000_000)
                }
                then()
            } catch is CancellationError { cancel() }
            catch OperationError.cancelled { cancel() }
            catch {
                let alert = UIAlertController(title: "Couldn’t Set Up Signing", message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                UIApplication.shared.topViewController()?.present(alert, animated: true)
                cancel()
            }
        }
    }
}

@MainActor
struct OmegaImportIdentityButton: View {
    var completion: () -> Void
    @State private var waiting = false
    @State private var issue: String?
    var body: some View {
        SwiftUI.Button("Use Existing Certificate") {
            guard let vc = UIApplication.shared.topViewController(), !waiting else { return }
            waiting = true
            Task { @MainActor in
                defer { waiting = false; completion() }
                do {
                    let team = try await AuthManager.shared.getAuthenticatedTeam()
                    _ = try await OmegaSigningRecovery.present(reason: .manual, team: team, from: vc)
                } catch { issue = "Open setup and confirm you’re signed in with the team that installed Omega Store." }
            }
        }.disabled(waiting)
            .alert("Signing Setup", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
                SwiftUI.Button("OK", role: .cancel) { issue = nil }
            } message: { Text(issue ?? "") }
    }
}
