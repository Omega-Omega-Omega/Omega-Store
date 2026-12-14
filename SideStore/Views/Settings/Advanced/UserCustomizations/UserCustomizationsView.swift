//
//  UserCustomizationsView.swift
//  SideStore
//
//  Created by Magesh K on 8/2/26.
//  Copyright © 2026 SideStore. All rights reserved.
//

import SwiftUI
import Minimuxer

struct UserCustomizationsView: View {
    @AppStorage(OmegaVerification.setting) private var useLoaderVerification = false
    @State private var confirmShortcutReset = false
    @State private var selectedBackend: GatewayBackend = selectedGatewayBackendCache
    @State private var isBackgroundServiceEnabled: Bool = UserDefaults.standard.isBackgroundServiceEnabled
    @State private var selectedBackgroundServiceMode: BackgroundServiceMode = UserDefaults.standard.backgroundServiceMode
    @State private var useOnDeviceAnisette: Bool = UserDefaults.standard.useOnDeviceAnisette
    @State private var showAnisetteRestartConfirmation: Bool = false
    @AppStorage("customizeInfoPlist") private var customizeInfoPlist = UserDefaults.standard.customizeInfoPlist
    @AppStorage("preferSheetForInfoPlistCustomization") private var preferSheetForInfoPlistCustomization = UserDefaults.standard.preferSheetForInfoPlistCustomization
    @AppStorage("customizeEntitlements") private var customizeEntitlements = UserDefaults.standard.customizeEntitlements
    @AppStorage("preferSheetForEntitlementsCustomization") private var preferSheetForEntitlementsCustomization = UserDefaults.standard.preferSheetForEntitlementsCustomization
    @AppStorage("customizeAppId") private var customizeAppId = UserDefaults.standard.customizeAppId
    @AppStorage("customizeAppIcon") private var customizeAppIcon = UserDefaults.standard.customizeAppIcon
    @AppStorage("customizeProvisioningProfile") private var customizeProvisioningProfile = UserDefaults.standard.customizeProvisioningProfile
    @State private var customizeAppExtensions: AppExtensionCustomization = UserDefaults.standard.customizeAppExtensions
    @State private var appImportSourceMode: AppImportSourceMode = UserDefaults.standard.appImportSourceMode
    @AppStorage("isClearCustomizationsOnUninstallEnabled") private var isClearCustomizationsOnUninstallEnabled = UserDefaults.standard.isClearCustomizationsOnUninstallEnabled
    @AppStorage("isAutoLaunchAppAfterInstallEnabled") private var isAutoLaunchAppAfterInstallEnabled = UserDefaults.standard.isAutoLaunchAppAfterInstallEnabled
    @AppStorage("autoFixAppGroupIDs") private var autoFixAppGroupIDs = UserDefaults.standard.autoFixAppGroupIDs
    @State private var preferResignedIPA: Bool = UserDefaults.standard.preferResignedIPA
    @State private var pendingPreferIPAOngoing: Bool = false
    @State private var showPreferIPAToggleAlert: Bool = false
    @AppStorage("isExportResignedAppEnabled") private var isExportResignedAppEnabled = UserDefaults.standard.isExportResignedAppEnabled
    @State private var enableEMPforWireguard: Bool = UserDefaults.standard.enableEMPforWireguard
    @State private var pendingEMPOption: Bool = false
    @State private var showEMPRestartConfirmation: Bool = false
    @State private var pendingBackendOption: GatewayBackend? = nil
    @State private var showBackendRestartConfirmation: Bool = false
    @AppStorage("skipNonCopyableBackupFiles") private var skipNonCopyableFiles = UserDefaults.standard.skipNonCopyableBackupFiles
    @AppStorage("appVerificationDisabled") private var appVerificationDisabled = UserDefaults.standard.appVerificationDisabled
    @AppStorage("isBundleIDVerificationEnabled") private var isBundleIDVerificationEnabled = UserDefaults.standard.isBundleIDVerificationEnabled
    @AppStorage("isiOSVersionVerificationEnabled") private var isiOSVersionVerificationEnabled = UserDefaults.standard.isiOSVersionVerificationEnabled
    @AppStorage("isAppVersionVerificationEnabled") private var isAppVersionVerificationEnabled = UserDefaults.standard.isAppVersionVerificationEnabled
    @AppStorage("isChecksumVerificationEnabled") private var isChecksumVerificationEnabled = UserDefaults.standard.isChecksumVerificationEnabled
    @AppStorage("isFileSizeVerificationEnabled") private var isFileSizeVerificationEnabled = UserDefaults.standard.isFileSizeVerificationEnabled
    @AppStorage("permissionCheckingDisabled") private var permissionCheckingDisabled = UserDefaults.standard.permissionCheckingDisabled
    @State private var isCellularRefreshEnabled: Bool = UserDefaults.standard.isCellularRefreshEnabled
    @State private var turnOnDataShortcutName: String = UserDefaults.standard.turnOnDataShortcutName
    @State private var turnOffDataShortcutName: String = UserDefaults.standard.turnOffDataShortcutName
    @State private var turnOnBaseDelayText: String = {
        let delay = CellularRefreshManager.shared.turnOnDataBaseDelayOverride ?? AppConstants.Shortcuts.defaultTurnOnDataBaseDelay
        return String(delay)
    }()
    @State private var turnOffBaseDelayText: String = {
        let delay = CellularRefreshManager.shared.turnOffDataBaseDelayOverride ?? AppConstants.Shortcuts.defaultTurnOffDataBaseDelay
        return String(delay)
    }()
    @State private var wireGuardExportURL: URL? = nil

    @State private var isFreeAccount: Bool = false

    struct EditDialogState: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        let placeholder: String
        let keyboardType: UIKeyboardType
        let onSave: (String) -> Void
    }

    @State private var editDialog: EditDialogState? = nil
    @State private var editingValueText: String = ""

    var body: some View {
        Form {
            installOptions
            verificationOptions
            customizationOptions
            storageOptions
            backgroundOptions
            cellularRefreshShortcutsSection
            connectionOptions
            accountOptions

            Section {
                NavigationLink("Theme Manager") { ThemePickerView() }
            } header: {
                Text("Appearance")
            }
        }
        .navigationTitle("Installation Options")
        #if !os(tvOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .alert("Reset Cellular Shortcuts?", isPresented: $confirmShortcutReset) {
            SwiftUI.Button("Reset", role: .destructive) { resetCellularDefaults() }
            SwiftUI.Button("Cancel", role: .cancel) {}
        } message: {
            Text("This restores the default shortcut names and delays. Shortcuts on your device stay unchanged.")
        }
        .alert("Change Verification Method?", isPresented: $showAnisetteRestartConfirmation) {
            SwiftUI.Button("Sign Out and Close", role: .destructive) {
                Task {
                    await AuthManager.shared.signOut(keepCertificate: true, keepAnisetteData: false)
                    UserDefaults.standard.useOnDeviceAnisette = useOnDeviceAnisette
                    exit(0)
                }
            }
            SwiftUI.Button("Cancel", role: .cancel) {
                useOnDeviceAnisette = UserDefaults.standard.useOnDeviceAnisette
            }
        } message: {
            Text("Omega Store will sign you out, clear local verification data and close. Reopen it to sign in again. Your signing certificate will be kept.")
        }
        .alert("Change EMProxy Settings?", isPresented: $showEMPRestartConfirmation) {
            SwiftUI.Button("Save and Close", role: .destructive) {
                enableEMPforWireguard = pendingEMPOption
                UserDefaults.standard.enableEMPforWireguard = pendingEMPOption
                exit(0)
            }
            SwiftUI.Button("Cancel", role: .cancel) {}
        } message: {
            Text("Omega Store will close. Reopen it to use the new EMProxy setting.")
        }
        .alert("Change Connection Backend?", isPresented: $showBackendRestartConfirmation) {
            SwiftUI.Button("Save and Close", role: .destructive) {
                if let newBackend = pendingBackendOption {
                    applyBackendChange(newBackend, restartRequired: true)
                }
            }
            SwiftUI.Button("Cancel", role: .cancel) {
                pendingBackendOption = nil
            }
        } message: {
            Text("Omega Store will close. Reopen it to use the new connection backend.")
        }
        .alert(pendingPreferIPAOngoing ? "Prefer Resigned IPA" : "Prefer App Bundle", isPresented: $showPreferIPAToggleAlert) {
            SwiftUI.Button("Switch") {
                preferResignedIPA = pendingPreferIPAOngoing
                UserDefaults.standard.preferResignedIPA = pendingPreferIPAOngoing
            }
            SwiftUI.Button("Cancel", role: .cancel) {
                pendingPreferIPAOngoing = preferResignedIPA
            }
        } message: {
            if pendingPreferIPAOngoing {
                Text("Packing the signed app into a temporary IPA can speed up transfers and uses extra storage during installation.")
            } else {
                Text("Transferring the app directly uses less temporary storage and can take longer.")
            }
        }
        .sheet(isPresented: Binding<Bool>(
            get: { wireGuardExportURL != nil },
            set: { if !$0 { wireGuardExportURL = nil } }
        )) {
            if let url = wireGuardExportURL {
                ActivityViewController(activityItems: [url])
            }
        }
        .alert(
            editDialog?.title ?? "",
            isPresented: Binding<Bool>(
                get: { editDialog != nil },
                set: { if !$0 { editDialog = nil } }
            )
        ) {
            TextField(editDialog?.placeholder ?? "", text: $editingValueText)
                #if !os(tvOS)
                .keyboardType(editDialog?.keyboardType ?? .default)
                #endif
            SwiftUI.Button("Save") {
                if let dialog = editDialog {
                    dialog.onSave(editingValueText)
                }
                editDialog = nil
            }
            .disabled(editDialog?.keyboardType == .decimalPad &&
                      !editingValueText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                      Self.delaySeconds(editingValueText) == nil)
            SwiftUI.Button("Cancel", role: .cancel) {
                editDialog = nil
            }
        } message: {
            Text(editDialog?.message ?? "")
        }
        .task {
            isFreeAccount = (try? await AuthManager.shared.getAuthenticatedTeam())?.type == .free
        }
    }

    private var installOptions: some View {
        Section {
            Picker("Import From", selection: appImportSourceModeBinding) {
                ForEach(AppImportSourceMode.allCases) { option in
                    Text(option.displayName).tag(option)
                }
            }
            Picker("App Extensions", selection: customizeAppExtensionsBinding) {
                ForEach(AppExtensionCustomization.allCases) { option in
                    Text(option.displayName).tag(option)
                }
            }
            Toggle("Open After Installation", isOn: $isAutoLaunchAppAfterInstallEnabled)
        } header: {
            Text("Installing Apps")
        } footer: {
            Text("App extensions can require additional App IDs. Removing them may disable features like widgets.")
        }
    }

    private var verificationOptions: some View {
        Section {
            Toggle("Verify Apps", isOn: Binding(
                get: { !appVerificationDisabled },
                set: { appVerificationDisabled = !$0 }
            ))
            DisclosureGroup("Verification Checks") {
                Toggle("Bundle Identifier", isOn: $isBundleIDVerificationEnabled)
                Toggle("System Version", isOn: $isiOSVersionVerificationEnabled)
                Toggle("App Version", isOn: $isAppVersionVerificationEnabled)
                Toggle("Checksum (SHA-256)", isOn: $isChecksumVerificationEnabled)
                Toggle("File Size", isOn: $isFileSizeVerificationEnabled)
                Toggle("Permissions", isOn: Binding(
                    get: { !permissionCheckingDisabled },
                    set: { permissionCheckingDisabled = !$0 }
                ))
            }
            .disabled(appVerificationDisabled)
        } header: {
            Text("App Verification")
        } footer: {
            if appVerificationDisabled {
                Label("Verification is off. Omega Store will skip these checks during installation.", systemImage: "exclamationmark.triangle")
            } else {
                Text("Omega Store checks the selected details when they’re available.")
            }
        }
    }

    private var customizationOptions: some View {
        Section {
            DisclosureGroup("Ask Before Signing") {
                Toggle("Edit Info.plist", isOn: $customizeInfoPlist)
                Toggle("Edit App ID", isOn: customizeInfoPlist ? .constant(true) : $customizeAppId)
                    .disabled(customizeInfoPlist)
                Toggle("Edit Entitlements", isOn: $customizeEntitlements)
                Toggle("Choose App Icon", isOn: $customizeAppIcon)
                Toggle("Choose Provisioning Profile", isOn: $customizeProvisioningProfile)
                if customizeInfoPlist {
                    Toggle("Show Info.plist in a Sheet", isOn: $preferSheetForInfoPlistCustomization)
                }
                if customizeEntitlements {
                    Toggle("Show Entitlements in a Sheet", isOn: $preferSheetForEntitlementsCustomization)
                }
            }

            Toggle(isOn: isFreeAccount ? .constant(true) : $autoFixAppGroupIDs) {
                settingLabel("Match App Group IDs", detail: isFreeAccount
                             ? "Required for free developer accounts."
                             : "Correct differences in capitalization automatically.")
            }
            .disabled(isFreeAccount)

            Toggle(isOn: Binding(
                get: { preferResignedIPA },
                set: { enabled in
                    pendingPreferIPAOngoing = enabled
                    showPreferIPAToggleAlert = true
                }
            )) {
                settingLabel("Prefer Resigned IPA", detail: "Use temporary storage for faster transfers.")
            }
            Toggle("Export Resigned IPAs", isOn: $isExportResignedAppEnabled)
        } header: {
            Text("Signing")
        }
    }

    private var storageOptions: some View {
        Section {
            Toggle("Skip Files That Can’t Be Backed Up", isOn: $skipNonCopyableFiles)
            Toggle("Clear Customizations on Uninstall", isOn: $isClearCustomizationsOnUninstallEnabled)
        } header: {
            Text("Backup and Removal")
        } footer: {
            Text("Clearing customizations removes the app’s profile assignments, certificate choices and metadata when you delete it.")
        }
    }

    private var backgroundOptions: some View {
        Section {
            Toggle("Keep Active in Background", isOn: Binding(
                get: { isBackgroundServiceEnabled },
                set: { enabled in
                    isBackgroundServiceEnabled = enabled
                    BackgroundServiceManager.setEnabled(enabled)
                }
            ))
            Picker("Background Service", selection: Binding(
                get: { selectedBackgroundServiceMode },
                set: { mode in
                    selectedBackgroundServiceMode = mode
                    BackgroundServiceManager.switchTo(mode: mode)
                }
            )) {
                ForEach(BackgroundServiceMode.allCases, id: \.self) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .disabled(!isBackgroundServiceEnabled)
        } header: {
            Text("Background Activity")
        } footer: {
            if isBackgroundServiceEnabled {
                Text(selectedBackgroundServiceMode.subtitle)
            } else {
                Text("Omega Store can use silent audio or low-power location updates to stay active.")
            }
        }
    }

    private var connectionOptions: some View {
        Section {
            Picker("Connection Backend", selection: Binding(
                get: { selectedBackend },
                set: { backend in
                    guard selectedBackend != backend else { return }
                    if UserDefaults.standard.isMinimuxerBackendHotswapEnabled {
                        applyBackendChange(backend, restartRequired: false)
                    } else {
                        pendingBackendOption = backend
                        showBackendRestartConfirmation = true
                    }
                }
            )) {
                ForEach(GatewayBackend.allCases, id: \.self) { backend in
                    Text(backend.rawValue).tag(backend)
                }
            }
            Toggle("EMProxy for WireGuard", isOn: Binding(
                get: { enableEMPforWireguard },
                set: { enabled in
                    pendingEMPOption = enabled
                    showEMPRestartConfirmation = true
                }
            ))
            SwiftUI.Button(action: exportWireGuardConfig) {
                Label("Export WireGuard Configuration", systemImage: "square.and.arrow.up")
            }
        } header: {
            Text("Connection")
        } footer: {
            Text("The exported configuration opens in WireGuard. Changing EMProxy requires reopening Omega Store.")
        }
    }

    private var accountOptions: some View {
        Section {
            Toggle("On-Device Anisette", isOn: Binding(
                get: { useOnDeviceAnisette },
                set: { enabled in
                    useOnDeviceAnisette = enabled
                    showAnisetteRestartConfirmation = true
                }
            ))
            .disabled(useLoaderVerification)
            NavigationLink("Anisette Configuration") { AnisetteDataView() }
            NavigationLink("SideSign Configuration") { SideSignConfigurationView() }
            SwiftUI.Button("Reset Local Verification Data", role: .destructive) {
                presentResetAdiDialog()
            }
        } header: {
            Text("Apple Account Verification")
        } footer: {
            if useLoaderVerification {
                Text("Loader verification is active. To use on-device Anisette, choose Use Standard Verification in setup.")
            } else {
                Text("On-device Anisette generates verification data locally. Resetting this data signs you out.")
            }
        }
    }

    private func settingLabel(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func editRow(_ title: String, value: String, action: @escaping () -> Void) -> some View {
        SwiftUI.Button(action: action) {
            settingLabel(title, detail: value)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
    }

    private var cellularRefreshShortcutsSection: some View {
        Section {
            Toggle("Refresh over Cellular", isOn: Binding(
                get: { isCellularRefreshEnabled },
                set: { enabled in
                    isCellularRefreshEnabled = enabled
                    CellularRefreshManager.shared.setEnabled(enabled)
                }
            ))
            DisclosureGroup("Shortcuts and Delays") {
                editRow("Turn On Cellular Shortcut", value: turnOnDataShortcutName, action: openTurnOnShortcutDialog)
                editRow("Turn Off Cellular Shortcut", value: turnOffDataShortcutName, action: openTurnOffShortcutDialog)
                editRow("Delay After Turning On", value: turnOnBaseDelayText + " s", action: openTurnOnBaseDelayDialog)
                editRow("Delay After Turning Off", value: turnOffBaseDelayText + " s", action: openTurnOffBaseDelayDialog)
                SwiftUI.Button("Reset Shortcut Settings", role: .destructive) { confirmShortcutReset = true }
            }
        } header: {
            Text("Cellular Data")
        } footer: {
            Text("When enabled, refresh uses your shortcuts to switch cellular data off and on if Wi-Fi is unavailable.")
        }
    }

    private func openTurnOnShortcutDialog() {
        editingValueText = turnOnDataShortcutName
        editDialog = EditDialogState(
            title: "Turn On Cellular Shortcut",
            message: "Enter the exact name shown in Shortcuts.",
            placeholder: AppConstants.Shortcuts.defaultTurnOnDataShortcutName,
            keyboardType: .default,
            onSave: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolved = trimmed.isEmpty ? AppConstants.Shortcuts.defaultTurnOnDataShortcutName : trimmed
                let sanitized = CellularRefreshManager.sanitizeShortcutName(resolved, fallback: AppConstants.Shortcuts.defaultTurnOnDataShortcutName)
                turnOnDataShortcutName = sanitized
                CellularRefreshManager.shared.setTurnOnDataShortcutName(sanitized)
            }
        )
    }

    private func openTurnOffShortcutDialog() {
        editingValueText = turnOffDataShortcutName
        editDialog = EditDialogState(
            title: "Turn Off Cellular Shortcut",
            message: "Enter the exact name shown in Shortcuts.",
            placeholder: AppConstants.Shortcuts.defaultTurnOffDataShortcutName,
            keyboardType: .default,
            onSave: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolved = trimmed.isEmpty ? AppConstants.Shortcuts.defaultTurnOffDataShortcutName : trimmed
                let sanitized = CellularRefreshManager.sanitizeShortcutName(resolved, fallback: AppConstants.Shortcuts.defaultTurnOffDataShortcutName)
                turnOffDataShortcutName = sanitized
                CellularRefreshManager.shared.setTurnOffDataShortcutName(sanitized)
            }
        )
    }

    private static func delaySeconds(_ input: String) -> TimeInterval? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        // CellularRefreshManager converts to UInt64 nanoseconds after adding up to two seconds.
        guard value.allSatisfy({ "0123456789.".contains($0) }),
              let seconds = Double(value), seconds.isFinite,
              (seconds + 2) * 1_000_000_000 < Double(UInt64.max) else { return nil }
        return seconds
    }

    private func openTurnOnBaseDelayDialog() {
        editingValueText = turnOnBaseDelayText
        editDialog = EditDialogState(
            title: "Delay After Turning On",
            message: "Enter the wait in seconds, or leave blank to use the default.",
            placeholder: String(AppConstants.Shortcuts.defaultTurnOnDataBaseDelay),
            keyboardType: .decimalPad,
            onSave: { newValue in
                if let delay = Self.delaySeconds(newValue) {
                    turnOnBaseDelayText = String(delay)
                    CellularRefreshManager.shared.setTurnOnDataBaseDelayOverride(delay)
                } else {
                    turnOnBaseDelayText = String(AppConstants.Shortcuts.defaultTurnOnDataBaseDelay)
                    CellularRefreshManager.shared.setTurnOnDataBaseDelayOverride(nil)
                }
            }
        )
    }

    private func openTurnOffBaseDelayDialog() {
        editingValueText = turnOffBaseDelayText
        editDialog = EditDialogState(
            title: "Delay After Turning Off",
            message: "Enter the wait in seconds, or leave blank to use the default.",
            placeholder: String(AppConstants.Shortcuts.defaultTurnOffDataBaseDelay),
            keyboardType: .decimalPad,
            onSave: { newValue in
                if let delay = Self.delaySeconds(newValue) {
                    turnOffBaseDelayText = String(delay)
                    CellularRefreshManager.shared.setTurnOffDataBaseDelayOverride(delay)
                } else {
                    turnOffBaseDelayText = String(AppConstants.Shortcuts.defaultTurnOffDataBaseDelay)
                    CellularRefreshManager.shared.setTurnOffDataBaseDelayOverride(nil)
                }
            }
        )
    }

    private func resetCellularDefaults() {
        CellularRefreshManager.shared.resetToDefaults()
        turnOnDataShortcutName = AppConstants.Shortcuts.defaultTurnOnDataShortcutName
        turnOffDataShortcutName = AppConstants.Shortcuts.defaultTurnOffDataShortcutName
        turnOnBaseDelayText = String(AppConstants.Shortcuts.defaultTurnOnDataBaseDelay)
        turnOffBaseDelayText = String(AppConstants.Shortcuts.defaultTurnOffDataBaseDelay)
    }

    private var customizeAppExtensionsBinding: Binding<AppExtensionCustomization> {
        Binding<AppExtensionCustomization>(
            get: { customizeAppExtensions },
            set: { newValue in
                customizeAppExtensions = newValue
                UserDefaults.standard.customizeAppExtensions = newValue
            }
        )
    }

    private var appImportSourceModeBinding: Binding<AppImportSourceMode> {
        Binding<AppImportSourceMode>(
            get: { appImportSourceMode },
            set: { newValue in
                appImportSourceMode = newValue
                UserDefaults.standard.appImportSourceMode = newValue
            }
        )
    }

    private func exportWireGuardConfig() {
        guard let url = Bundle.main.url(forResource: "SideStore", withExtension: "conf") else {
            if let top = UIApplication.shared.topViewController() {
                let toastView = ToastView(text: NSLocalizedString("Configuration Unavailable", comment: ""), detailText: "The WireGuard configuration is missing from this copy of Omega Store.")
                toastView.show(in: top)
            }
            return
        }
        wireGuardExportURL = url
    }

    private func presentResetAdiDialog() {
        guard let top = UIApplication.shared.topViewController() else { return }
        let alertController = UIAlertController(
            title: NSLocalizedString("Reset Local Verification Data?", comment: ""),
            message: NSLocalizedString("This signs you out of Omega Store and clears local Anisette data from Keychain. Your signing certificate will be kept.", comment: ""),
            preferredStyle: .alert
        )
        let contentVC = ResetAdiAlertViewController()
        alertController.setValue(contentVC, forKey: "contentViewController")

        let cancelAction = UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil)
        let resetAction = UIAlertAction(title: NSLocalizedString("Reset & Sign Out", comment: ""), style: .destructive) { _ in
            let keepHeaders = contentVC.isKeepHeadersChecked
            Task {
                await AuthManager.shared.signOut(keepCertificate: true, keepAnisetteData: false, keepAnisetteHeaders: keepHeaders)
                debugLog("Reset adi.pb (keepAnisetteHeaders: \(keepHeaders)) and signed out")
                if let topVC = UIApplication.shared.topViewController() {
                    let detail = keepHeaders
                        ? NSLocalizedString("Sign in again to create new verification data.", comment: "")
                        : NSLocalizedString("Signed out and restored the default verification headers.", comment: "")
                    ToastView(
                        text: NSLocalizedString("Local Verification Data Reset", comment: ""),
                        detailText: detail
                    ).show(in: topVC)
                }
            }
        }

        alertController.addAction(cancelAction)
        alertController.addAction(resetAction)
        top.present(alertController, animated: true, completion: nil)
    }

    private func applyBackendChange(_ newBackend: GatewayBackend, restartRequired: Bool) {
        selectedBackend = newBackend
        selectedGatewayBackendCache = newBackend
        UserDefaults.standard.minimuxerGatewayBackend = newBackend.rawValue
        UserDefaults.standard.synchronize()
        if restartRequired {
            exit(0)
        } else {
            syncMinimuxerBackendFromUserDefaults()
        }
    }
}
