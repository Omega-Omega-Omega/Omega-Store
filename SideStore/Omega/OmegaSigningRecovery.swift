import SwiftUI
import SideSign
import UniformTypeIdentifiers

/// Certificate recovery must never resubmit a CSR or revoke a different identity.
enum OmegaSigningReason: Error, Equatable {
    case existing, limit, manual

    static func preferExisting(personal: Bool, hasDevelopmentCertificate: Bool, installedSignerListed: Bool) -> Bool {
        installedSignerListed || (personal && hasDevelopmentCertificate)
    }

    static func recovery(for error: Error) -> Self? {
        if let reason = error as? Self { return reason }
        if case DeveloperPortalError.tooManyCertificates = error { return .limit }
        return nil
    }

    var message: String {
        switch self {
        case .limit: return "Apple can’t issue another certificate. A development certificate or a request is already on this team. If a request is pending, wait for Apple to finish processing it."
        case .existing: return "Your team already has a development certificate. Import the protected .p12 for that certificate to sign new apps and updates."
        case .manual: return "Choose a password-protected .p12 containing the development certificate and signing key for this team."
        }
    }
}

@MainActor
struct OmegaSigningRecovery: View {
    let reason: OmegaSigningReason
    let team: ALTTeam
    let finish: (Bool) -> Void
    @State private var choosing = false
    @State private var selected: URL?
    @State private var password = ""
    @State private var busy = false
    @State private var message: String?
    @State private var completed = false

    var body: some View {
        NavigationView {
            List {
                Section {
                    Label(completed ? "Ready to Sign" : "Use an Existing Certificate",
                          systemImage: completed ? "checkmark.seal.fill" : "person.badge.key.fill").font(.headline)
                    Text(completed ? "The signing key was verified and saved in this device’s Keychain. Remove temporary copies of the .p12 from Files and your Mac." : reason.message)
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if completed {
                    SwiftUI.Button("Continue") { finish(true) }
                } else {
                    Section {
                        SwiftUI.Button {
                            choosing = true
                        } label: {
                            Label(selected?.lastPathComponent ?? "Choose .p12 File", systemImage: "folder")
                        }.accessibilityIdentifier("omega.chooseIdentity")
                        if selected != nil {
                            SecureField("File password", text: $password)
                                .textInputAutocapitalization(.never).disableAutocorrection(true)
                                .accessibilityIdentifier("omega.identityPassword")
                            SwiftUI.Button {
                                activate()
                            } label: {
                                if busy { ProgressView("Verifying…") }
                                else { Text("Verify and Use Certificate") }
                            }.disabled(password.isEmpty || busy)
                        }
                        if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
                    } footer: {
                        Text("Enter the password you set when exporting the file. It stays on this device. Apple verifies your team's certificate list.")
                    }.disabled(busy)
                    Section {
                        DisclosureGroup("Get the file from Xcode") {
                            Text("In Xcode Settings, open Apple Accounts, select the team and choose Manage Certificates. Control-click the active Apple Development certificate and choose Export Certificate.")
                            Text("Use a strong, unique password. In Finder, select your iPhone, open Files and drag the protected file onto Omega Store. Choose it here under On My iPhone.")
                        }
                    } footer: {
                        Text("A .cer file has no signing key. You can still refresh eligible apps without importing a key. Revoking a certificate may stop installed apps from opening.")
                    }
                }
            }
            .navigationTitle("App Signing").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SwiftUI.Button(completed ? "Done" : "Not Now") { password = ""; finish(completed) }
                        .disabled(busy).accessibilityIdentifier("omega.deferIdentity")
                }
            }
        }.navigationViewStyle(.stack)
        .interactiveDismissDisabled()
        .fileImporter(isPresented: $choosing,
                      allowedContentTypes: ["p12", "pfx", "pkcs12"].compactMap { UTType(filenameExtension: $0) }) { result in
            guard case .success(let url) = result else { return }
            selected = url
            password = ""
            message = nil
        }
    }

    private func activate() {
        guard let url = selected, !busy, !password.isEmpty else { return }
        busy = true
        message = nil
        let passphrase = password
        password = ""
        Task { @MainActor in
            defer { busy = false }
            do {
                let data = try await Task.detached { try Self.read(url) }.value
                try await OmegaIdentityImport.activate(data, password: passphrase, team: team)
                selected = nil
                completed = true
            } catch {
                if error is CocoaError { message = "Can’t read this identity. Choose a local .p12 or .pfx file under 4 MB." }
                else { message = error.localizedDescription }
            }
        }
    }

    nonisolated static func read(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard url.isFileURL, ["p12", "pkcs12", "pfx"].contains(url.pathExtension.lowercased()),
              info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, (1...4_194_304).contains(size) else { throw CocoaError(.fileReadCorruptFile) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let bytes = try handle.read(upToCount: 4_194_305), bytes.count == size else { throw CocoaError(.fileReadCorruptFile) }
        return bytes
    }

    static func present(reason: OmegaSigningReason, team: ALTTeam, from presenter: UIViewController) async throws -> ALTCertificate? {
        // The certificate creation confirmation may still be closing when Apple returns an error.
        for _ in 0..<12 where presenter.presentedViewController?.isBeingDismissed == true {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard presenter.viewIfLoaded?.window != nil, presenter.presentedViewController == nil,
              !presenter.isBeingDismissed else { throw OperationError.cancelled }
        let success = await withCheckedContinuation { (result: CheckedContinuation<Bool, Never>) in
            var finished = false
            let recovery = Self(reason: reason, team: team) { [weak presenter] active in
                guard !finished else { return }
                finished = true
                guard let presenter else { result.resume(returning: false); return }
                presenter.dismiss(animated: true) { result.resume(returning: active) }
            }
            let controller = UIHostingController(rootView: recovery)
            controller.isModalInPresentation = true
            presenter.present(controller, animated: true)
        }
        return success ? CertificateManager.shared.activeCertificate?.certificate : nil
    }
}
