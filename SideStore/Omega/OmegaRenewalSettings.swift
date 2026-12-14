import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

@MainActor
struct OmegaRenewalSettings: View {
    @ObservedObject private var renewal = OmegaRenewal.shared
    @AppStorage("isBackgroundRefreshEnabled") private var automatic = true
    @AppStorage("omega.renew.includeApps") private var includeApps = false
    @AppStorage("omega.renew.alerts") private var alerts = false
    @Environment(\.scenePhase) private var phase
    @State private var release: OmegaRenewPolicy.Release?
    @State private var package: OmegaRenewPackage?
    @State private var approved: OmegaRenewPackage?
    @State private var choosing = false
    @State private var checksum = ""
    @State private var busy = false
    @State private var updateStatus: String?
    @State private var problem: String?

    var body: some View {
        List {
            renewalSection
            reminders
            updates
            importSection
        }
        .navigationTitle("Renewal & Updates")
        .navigationBarTitleDisplayMode(.inline)
        .task { await renewal.load() }
        .onChange(of: phase) { value in
            if value == .active { Task { await renewal.load() } }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [UTType(filenameExtension: "ipa") ?? .data]) { result in
            guard case .success(let url) = result else { return }
            let pin = digest
            prepare { try await Task.detached { try OmegaRenewPackage.fromFiles(url, checksum: pin) }.value }
        }
        .sheet(item: $package, onDismiss: finishReview) { item in
            review(item).interactiveDismissDisabled()
        }
        .alert("Omega Store", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            SwiftUI.Button("OK", role: .cancel) { problem = nil }
        } message: { Text(problem ?? "") }
    }

    private var renewalSection: some View {
        Section {
            if let date = renewal.expiry {
                HStack {
                    Label("Expires", systemImage: "calendar")
                    Spacer()
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .foregroundColor(date.timeIntervalSinceNow <= OmegaRenewPolicy.threshold ? .orange : .secondary)
                }
            }
            SwiftUI.Button {
                Task { _ = await renewal.renew(manual: true) }
            } label: {
                if renewal.running { ProgressView("Renewing…") }
                else { Label("Renew Omega Store Now", systemImage: "arrow.clockwise") }
            }.disabled(renewal.running || busy)
            Toggle("Renew Automatically", isOn: $automatic)
                .onChange(of: automatic) { enabled in
                    AppDelegate.updateBackgroundFetch(enabled)
                    if enabled { Task { await renewal.foreground() } }
                }
            if automatic {
                Toggle("Include Other Active Apps", isOn: $includeApps)
                if UIApplication.shared.backgroundRefreshStatus != .available {
                    Label("Background App Refresh is unavailable. Open Omega Store to renew.", systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            if let message = renewal.status {
                VStack(alignment: .leading, spacing: 4) {
                    Text(message)
                    if let attempt = renewal.lastAttempt {
                        Text(attempt.formatted(date: .abbreviated, time: .shortened)).foregroundColor(.secondary)
                    }
                }.font(.footnote)
            }
        } header: { Text("Signing") } footer: {
            Text("With three days left, Store tries to renew profiles when opened or when iOS provides background time. Keep your local VPN connected. iOS can delay renewal. Check the date before it expires.")
        }
    }

    private var reminders: some View {
        Section {
            if renewal.notifications == .denied {
                SwiftUI.Button("Allow Notifications in Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } else {
                Toggle("Expiration Alerts", isOn: Binding(
                    get: { alerts && renewal.notifications == .authorized },
                    set: { enabled in Task { await renewal.setAlerts(enabled) } }
                ))
            }
        } footer: { Text("Get reminders three days, one day and six hours before Omega Store expires, plus recovery instructions at expiration.") }
    }

    private var updates: some View {
        Section {
            HStack {
                Label("Installed", systemImage: "app.badge")
                Spacer()
                Text((try? OmegaRenewPackage.current().label) ?? "Unknown").foregroundColor(.secondary)
            }
            SwiftUI.Button("Check for Updates") {
                busy = true
                release = nil
                updateStatus = "Checking the official release…"
                Task {
                    defer { busy = false }
                    do {
                        let update = try await OmegaRenewPackage.check()
                        if case .available(let item) = update { release = item }
                        updateStatus = update.message
                    } catch {
                        updateStatus = nil
                        problem = error.localizedDescription
                    }
                }
            }.disabled(busy || renewal.running)
            if let release {
                SwiftUI.Button("Download and Review " + release.version.label) {
                    prepare { try await OmegaRenewPackage.prepare(release) }
                }.disabled(busy || renewal.running)
            }
            if let message = updateStatus {
                HStack {
                    if busy { ProgressView() }
                    Text(message).font(.footnote).foregroundColor(.secondary)
                }
            }
        } header: { Text("Store updates") } footer: {
            Text("Only releases published through Omega’s official GitHub feed are checked. You approve each update after reviewing its identity and permissions.")
        }
    }

    private var digest: String {
        checksum.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
    }

    private var importSection: some View {
        Section {
            TextField("Expected SHA-256", text: $checksum)
                .textInputAutocapitalization(.never).disableAutocorrection(true)
                .font(.system(.footnote, design: .monospaced))
            SwiftUI.Button("Choose Store IPA…") { choosing = true }
                .disabled(!OmegaRenewPolicy.validDigest(digest) || busy || renewal.running)
        } header: { Text("Update from Files") } footer: {
            Text("Only use a build you trust. Paste the checksum from your build’s .ipa.sha256 file, then select its unsigned Omega-Store.ipa. This app will have access to your existing Store data.")
        }
    }

    private func prepare(_ action: @escaping () async throws -> OmegaRenewPackage) {
        guard !busy else { return }
        busy = true
        updateStatus = "Verifying the update…"
        Task {
            defer { busy = false; updateStatus = nil }
            do {
                let item = try await action()
                approved = nil
                package = item
            } catch { problem = error.localizedDescription }
        }
    }

    private func review(_ item: OmegaRenewPackage) -> some View {
        NavigationView {
            List {
                Section {
                    Text("Omega Store " + item.version.label).font(.headline)
                    Text(item.official ? "Official GitHub release" : "Local build from Files")
                    Text("com.omega.store · AltWidget").font(.footnote)
                    if OmegaSignedLocSim.available || (OmegaCatalog.personal && !item.personal) {
                        Label("This update replaces your personal Store build. Its device-specific LocSim installer or personal features may no longer be available.", systemImage: "exclamationmark.triangle")
                            .foregroundColor(.orange)
                    }
                } footer: {
                    Text("The update will replace this app using the same team and shared app group. Omega Store may close. Reopen it after installation.")
                }
                Section {
                    ForEach(item.capabilities, id: \.self) { name in
                        Text(name).font(.system(.footnote, design: .monospaced))
                    }
                } header: { Text("Requested entitlements") } footer: {
                    Text("The app and widget share Omega Store’s data. Your provisioning profiles determine which capabilities Apple permits.")
                }
                Section {
                    Text(item.digest).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                } header: { Text("Verified SHA-256") }
                Section {
                    SwiftUI.Button("Install Update", role: .destructive) {
                        approved = item
                        package = nil
                    }
                }
            }
            .navigationTitle("Review Update")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SwiftUI.Button("Cancel") {
                        item.discard()
                        package = nil
                    }
                }
            }
        }.navigationViewStyle(.stack)
    }

    private func finishReview() {
        guard let item = approved else { return }
        approved = nil
        guard !renewal.running, !AppManager.shared.isActivelyManagingAnyApp else {
            item.discard()
            problem = OmegaRenewPolicy.Failure.busy.localizedDescription
            return
        }
        guard PairingFileManager.shared.hasPairingFile() else {
            item.discard()
            problem = "Complete device pairing in Settings before installing a Store update."
            return
        }
        guard let presenter = UIApplication.shared.topViewController() else {
            item.discard()
            problem = OmegaRenewPolicy.Failure.busy.localizedDescription
            return
        }
        busy = true
        updateStatus = "Checking signing…"
        OmegaSigningView.prepare(from: presenter, cancel: {
            busy = false
            updateStatus = nil
            item.discard()
        }) {
            installReviewed(item)
        }
    }

    private func installReviewed(_ item: OmegaRenewPackage) {
        guard !renewal.running, !AppManager.shared.isActivelyManagingAnyApp, OmegaSigningView.ready else {
            busy = false
            updateStatus = nil
            item.discard()
            problem = OmegaRenewPolicy.Failure.busy.localizedDescription
            return
        }
        updateStatus = "Signing and installing…"
        AppManager.shared.install(.app(item), presentingViewController: UIApplication.shared.topViewController()) { result in
            item.discard()
            Task { @MainActor in
                busy = false
                updateStatus = nil
                if case .failure(let error) = result { problem = error.localizedDescription }
                else { updateStatus = "Reopen Omega Store to finish the update." }
            }
        }
    }
}
