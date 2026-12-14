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
    @State private var showingLocal = false
    @State private var acknowledgedReplacement = false
    @State private var changingAlerts = false
    @Environment(\.dynamicTypeSize) private var typeSize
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
        .listStyle(.insetGrouped)
        .navigationTitle("Renewal & Updates")
        .navigationBarTitleDisplayMode(.inline)
        .task { await renewal.load() }
        #if DEBUG && targetEnvironment(simulator)
        .task {
            // The simulator harness supplies a fixed local file and digest. Use
            // the ordinary Files validator. Nothing here can approve an install.
            guard ProcessInfo.processInfo.arguments.contains("--omega-qa-review-update") else { return }
            let fm = FileManager.default
            guard let cache = try? fm.url(for: .cachesDirectory, in: .userDomainMask,
                                          appropriateFor: nil, create: false) else { return }
            let source = cache.appendingPathComponent("OmegaQAUpdate.ipa")
            guard let line = try? String(contentsOf: source.appendingPathExtension("sha256"), encoding: .utf8),
                  let token = line.split(whereSeparator: { $0.isWhitespace }).first else { return }
            let pin = String(token)
            prepare { try await Task.detached { try OmegaRenewPackage.fromFiles(source, checksum: pin) }.value }
        }
        #endif
        .onChange(of: phase) { value in
            if value == .active { Task { await renewal.load() } }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [UTType(filenameExtension: "ipa") ?? .data]) { result in
            guard case .success(let url) = result else {
                if case .failure(let error) = result, (error as NSError).code != NSUserCancelledError {
                    problem = error.localizedDescription
                }
                return
            }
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
                let remaining = date.timeIntervalSinceNow
                let soon = remaining <= OmegaRenewPolicy.threshold
                let title = remaining <= 0 ? "Expired" : (soon ? "Expires Soon" : "Expires")
                if typeSize.isAccessibilitySize || soon {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(title, systemImage: soon ? "exclamationmark.triangle" : "calendar")
                        Text(date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                    }.accessibilityElement(children: .combine)
                } else {
                    HStack {
                        Label(title, systemImage: "calendar")
                        Spacer()
                        Text(date.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                    }.accessibilityElement(children: .combine)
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
        } header: { Text("Renewal") } footer: {
            Text(automatic
                ? "With three days left, Omega Store tries to renew when you open it or when iOS allows background activity. Keep your local VPN connected."
                : "Keep your local VPN connected and renew manually before the expiration date.")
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
                    set: { enabled in
                        changingAlerts = true
                        Task {
                            await renewal.setAlerts(enabled)
                            changingAlerts = false
                        }
                    }
                )).disabled(changingAlerts)
                if let message = renewal.alertFailure {
                    Label(message, systemImage: "exclamationmark.triangle").font(.footnote)
                }
            }
        } footer: { Text("Get reminders 3 days, 1 day and 6 hours before expiration, and recovery steps if Omega Store expires.") }
    }

    private var updates: some View {
        Section {
            HStack {
                Label("Installed", systemImage: "app.badge")
                Spacer()
                Text((try? OmegaRenewPackage.current().label) ?? "Unknown").foregroundColor(.secondary)
            }
            SwiftUI.Button("Check for Updates") {
                guard !busy else { return }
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
        } header: { Text("Store Updates") } footer: {
            Text("Check the official Omega Apps source. You’ll review each update before installation.")
        }
    }

    private var digest: String {
        checksum.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
    }

    private var importSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showingLocal) {
                Text("Paste the SHA-256 from a trusted .ipa.sha256 file, then choose the matching unsigned Omega-Store.ipa.")
                    .font(.footnote).foregroundStyle(.secondary)
                TextField("Expected SHA-256", text: $checksum)
                    .textInputAutocapitalization(.never).disableAutocorrection(true)
                    .font(.system(.footnote, design: .monospaced))
                if !checksum.isEmpty && !OmegaRenewPolicy.validDigest(digest) {
                    Label("Enter a 64-character checksum.", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                }
                SwiftUI.Button("Choose Store IPA…") { choosing = true }
                    .disabled(!OmegaRenewPolicy.validDigest(digest) || busy || renewal.running)
            } label: {
                Label("Update from Files", systemImage: "folder")
            }
        } footer: {
            if showingLocal { Text("Only install builds you trust. Updates have access to your Store data.") }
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
                acknowledgedReplacement = false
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
                    if item.replacesPersonalInstaller {
                        Label("Your personal LocSim installer will be removed from Omega Store. The installed LocSim app will stay on this device.", systemImage: "exclamationmark.triangle")
                            .font(.callout)
                        Toggle("Replace Personal Installer", isOn: $acknowledgedReplacement)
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
                    SwiftUI.Button("Install Update") {
                        guard !item.replacesPersonalInstaller || acknowledgedReplacement else { return }
                        approved = item
                        package = nil
                    }.disabled(item.replacesPersonalInstaller && !acknowledgedReplacement)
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
        let ready = OmegaSigningView.ready
        guard !renewal.running, !AppManager.shared.isActivelyManagingAnyApp, ready else {
            busy = false
            updateStatus = nil
            item.discard()
            problem = (ready ? OmegaRenewPolicy.Failure.busy : .signing).localizedDescription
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
