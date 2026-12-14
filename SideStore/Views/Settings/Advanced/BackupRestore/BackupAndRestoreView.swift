import SwiftUI
import UniformTypeIdentifiers

struct BackupAndRestoreView: View {
    private enum Step {
        case overview
        case restore(Data)
        case password(String)
        case export
    }

    @State private var step = Step.overview
    @State private var selectingFile = false
    @State private var filePassword = ""
    @State private var applePassword = ""
    @State private var includePassword = false
    @State private var working = false
    @State private var status: String?
    @State private var sharing = false
    @State private var exportFileURL: URL?

    var body: some View {
        Form {
            switch step {
            case .overview:
                Section {
                    SwiftUI.Button { selectingFile = true } label: {
                        Label("Import Account", systemImage: "square.and.arrow.down")
                    }
                    SwiftUI.Button { transition(to: .export) } label: {
                        Label("Export Account", systemImage: "square.and.arrow.up")
                    }
                } header: {
                    Text("Account Backup")
                } footer: {
                    Text("An encrypted backup contains your account, certificate and verification data. Keep it private. Manage device pairing separately in Pairing Files.")
                }
            case .restore(let data):
                Section {
                    SecureField("Backup password", text: $filePassword)
                    SwiftUI.Button("Restore Account", role: .destructive) { restore(data) }
                        .disabled(filePassword.isEmpty)
                } header: {
                    Text("Import Account")
                } footer: {
                    Text("Restoring replaces the current account and its signing settings. Only use a backup you created.")
                }
                cancel
            case .password(let email):
                Section {
                    SecureField("Apple Account password", text: $applePassword)
                        .textContentType(.password)
                    SwiftUI.Button("Save Password") {
                        AuthManager.shared.password = applePassword
                        transition(to: .overview)
                        status = "Account imported."
                    }.disabled(applePassword.isEmpty)
                } header: {
                    Text("Account Imported")
                } footer: {
                    Text("The backup didn’t include a password for \(email). Enter it here or sign in later.")
                }
                Section {
                    SwiftUI.Button("Sign In Later") { transition(to: .overview) }
                }
            case .export:
                Section {
                    SecureField("New backup password", text: $filePassword)
                        .textContentType(.newPassword)
                    Toggle("Include Apple Account Password", isOn: $includePassword)
                } header: {
                    Text("Export Account")
                } footer: {
                    Text("Choose a strong password different from your Apple Account password. You’ll need it to restore this file.")
                }
                Section {
                    SwiftUI.Button("Export Encrypted Backup…") { exportBackup() }
                        .disabled(filePassword.isEmpty)
                }
                cancel
            }
            if working {
                ProgressView("Restoring account…")
            }
            if let status {
                Text(status).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .disabled(working)
        .navigationTitle("Backup & Restore")
        #if !os(tvOS)
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $selectingFile, allowedContentTypes: [UTType(filenameExtension: "sideconf") ?? .data]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                transition(to: .restore(try Data(contentsOf: url)))
            } catch CocoaError.userCancelled {
                return
            } catch {
                status = error.localizedDescription
            }
        }
        #else
        .sheet(isPresented: $selectingFile) {
            DocumentPickerView(contentTypes: [UTType(filenameExtension: "sideconf") ?? .data]) { url in
                selectingFile = false
                guard let url else { return }
                do { transition(to: .restore(try Data(contentsOf: url))) }
                catch { status = error.localizedDescription }
            }
        }
        #endif
        .sheet(isPresented: $sharing, onDismiss: {
            if let exportFileURL { try? FileManager.default.removeItem(at: exportFileURL) }
            exportFileURL = nil
        }) {
            if let exportFileURL {
                ActivityViewController(activityItems: [exportFileURL])
            }
        }
    }

    private var cancel: some View {
        Section {
            SwiftUI.Button("Cancel", role: .cancel) { transition(to: .overview) }
        }
    }

    private func transition(to next: Step) {
        filePassword = ""
        applePassword = ""
        includePassword = false
        status = nil
        step = next
    }

    private func restore(_ data: Data) {
        guard !working, !filePassword.isEmpty else { return }
        working = true
        status = nil
        Task { @MainActor in
            defer { working = false }
            do {
                let account = try await ImportExport.importAccount(data, filePassword: filePassword)
                if account.password?.isEmpty == false {
                    transition(to: .overview)
                    status = "Account imported."
                } else {
                    transition(to: .password(account.email))
                }
            } catch {
                filePassword = ""
                status = error.localizedDescription
            }
        }
    }

    private func exportBackup() {
        do {
            let data = try ImportExport.exportAccount(password: filePassword, includeApplePassword: includePassword)
            let destination = FileManager.default.temporaryDirectory.appendingPathComponent(AppConstants.accountConfigurationFileName)
            try data.write(to: destination, options: [.atomic, .completeFileProtection])
            transition(to: .overview)
            exportFileURL = destination
            sharing = true
        } catch {
            filePassword = ""
            status = error.localizedDescription
        }
    }
}

#if !os(tvOS)
struct DocumentPickerView: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onPick: (URL?) -> Void
    
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: false)
        picker.delegate = context.coordinator
        return picker
    }
    
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }
    
    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL?) -> Void
        init(onPick: @escaping (URL?) -> Void) {
            self.onPick = onPick
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls.first)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick(nil)
        }
    }
}
#else
struct DocumentPickerView: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onPick: (URL?) -> Void
    
    func makeUIViewController(context: Context) -> UIViewController {
        let vc = UIViewController()
        DispatchQueue.main.async {
            TVWebFileTransferManager.shared.startImport(
                contentTypes: contentTypes,
                title: "Import File",
                presentingVC: vc
            ) { url in
                onPick(url)
            }
        }
        return vc
    }
    
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}
#endif
