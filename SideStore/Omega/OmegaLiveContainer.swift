#if os(iOS)
import UIKit
import UniformTypeIdentifiers

/// iOS owns the handoff between apps. The Store never shares sign-in information
/// or private source URLs and never treats a completed share as an install.
@MainActor
enum OmegaLiveContainer {
    static var isInstalled: Bool { UIApplication.shared.canOpenURL(OmegaLivePackage.openURL) }

    nonisolated static func cleanup(_ url: URL) { OmegaLivePackage.cleanup(url) }

    static func present(from presenter: UIViewController, nativeInstall: @escaping (URL) -> Void) {
        let hub = LiveContainerController(nativeInstall: nativeInstall)
        let navigation = UINavigationController(rootViewController: hub)
        navigation.navigationBar.prefersLargeTitles = true
        navigation.modalPresentationStyle = .formSheet
        show(navigation, from: presenter)
    }

    static func choose(for url: URL, bundleID: String? = nil, sha256: String? = nil,
                       from presenter: UIViewController, onCancel: @escaping () -> Void = {},
                       native: @escaping () -> Void) {
        let choice = OmegaLiveChoice(native: native, cancel: onCancel)
        guard isInstalled, bundleID.flatMap(OmegaLivePackage.nativeReason) == nil,
              url.isFileURL || OmegaLivePackage.usable(url) else { return choice.performNative() }
        let alert = UIAlertController(title: "Where do you want to install?",
            message: "Install on this device for full iOS features, or send a copy of the IPA to LiveContainer. Apps inside LiveContainer share its access and storage.",
            preferredStyle: .alert)
        let install = UIAlertAction(title: "On This Device", style: .default) { [weak presenter] _ in
            guard let presenter else { return choice.cancel() }
            afterDismissal(from: presenter, cancelled: choice.cancel, perform: choice.performNative)
        }
        alert.addAction(install)
        alert.preferredAction = install
        alert.addAction(UIAlertAction(title: "LiveContainer", style: .default) { [weak presenter] _ in
            guard let presenter else { return choice.cancel() }
            prepare(url, id: bundleID, hash: sha256, from: presenter, choice: choice)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in choice.cancel() })
        show(alert, from: presenter, cancelled: choice.cancel)
    }

    fileprivate static func show(_ modal: UIViewController, from presenter: UIViewController,
                                 cancelled: @escaping () -> Void = {}, completion: (() -> Void)? = nil) {
        afterDismissal(from: presenter, cancelled: cancelled) {
            presenter.present(modal, animated: true, completion: completion)
        }
    }

    // The install confirmation or document picker can still be transitioning
    // when its action fires. Wait for UIKit before presenting the next step.
    private static func afterDismissal(from presenter: UIViewController, cancelled: @escaping () -> Void = {},
                                       perform: @escaping () -> Void) {
        guard presenter.viewIfLoaded?.window != nil else { return cancelled() }
        guard let outgoing = presenter.presentedViewController else { return perform() }
        guard outgoing is UIAlertController || outgoing is UIDocumentPickerViewController else { return cancelled() }
        if outgoing.isBeingDismissed, let transition = outgoing.transitionCoordinator,
           transition.animate(alongsideTransition: nil, completion: { context in
               if context.isCancelled { cancelled() } else { perform() }
           }) { return }
        outgoing.dismiss(animated: true, completion: perform)
    }

    fileprivate static func prepare(_ source: URL?, id: String? = nil, hash: String? = nil,
                                    from presenter: UIViewController, choice: OmegaLiveChoice? = nil,
                                    installHost: ((URL) -> Void)? = nil, publicLink: Bool = false) {
        let title = source == nil ? "Checking LiveContainer…" : "Checking IPA…"
        let progress = UIAlertController(title: title, message: source == nil
            ? "Downloading the official standalone release and verifying its checksum."
            : "Checking the app identifier and required iOS features.", preferredStyle: .alert)
        var task: Task<Void, Never>?
        progress.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
            task?.cancel()
            choice?.cancel()
        })
        show(progress, from: presenter, cancelled: { choice?.cancel() }) { [weak presenter, weak progress] in
            task = Task { @MainActor [weak presenter, weak progress] in
                let result: Result<OmegaLivePackage.App, Error>
                do { result = .success(try await OmegaLivePackage.prepare(source: source, bundleID: id, sha256: hash)) }
                catch { result = .failure(error) }
                guard !Task.isCancelled, let presenter, let progress else {
                    if case .success(let app) = result { cleanup(app.file) }
                    choice?.cancel()
                    return
                }
                progress.dismiss(animated: true) {
                    switch result {
                    case .success(let app):
                        if let installHost {
                            reviewHost(app, from: presenter, install: installHost)
                        } else {
                            choice?.cancel()
                            reviewGuest(app, from: presenter, publicURL: publicLink ? source : nil)
                        }
                    case .failure(let error):
                        let issue = error as? OmegaLivePackage.Problem
                        let nativeOnly = issue == .locSim || issue == .unsupported
                        let message = issue?.errorDescription ?? (source == nil
                            ? "Check your connection or review the official release notes and try again."
                            : "The IPA couldn’t be read. Choose a complete IPA from a trusted source.")
                        let alert = UIAlertController(title: nativeOnly ? "Requires Native Installation" : "Couldn’t Prepare IPA",
                                                      message: message, preferredStyle: .alert)
                        if nativeOnly, let choice {
                            alert.addAction(UIAlertAction(title: "On This Device", style: .default) { _ in
                                afterDismissal(from: presenter, cancelled: choice.cancel, perform: choice.performNative)
                            })
                        } else {
                            choice?.cancel()
                        }
                        alert.addAction(UIAlertAction(title: nativeOnly && choice != nil ? "Cancel" : "OK", style: .cancel) { _ in
                            choice?.cancel()
                        })
                        show(alert, from: presenter, cancelled: { choice?.cancel() })
                    }
                }
            }
        }
    }

    private static func reviewHost(_ app: OmegaLivePackage.App, from presenter: UIViewController,
                                   install: @escaping (URL) -> Void) {
        let alert = UIAlertController(title: "Install LiveContainer \(app.version)?",
            message: "The IPA matches the official nightly release on GitHub. This prerelease uses a native app slot and needs its own refresh. Keep the Share extension if you want to import directly from the share sheet.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Install", style: .default) { _ in
            afterDismissal(from: presenter) {
                presenter.dismiss(animated: true) { install(app.file) }
            }
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in cleanup(app.file) })
        show(alert, from: presenter)
    }

    private static func reviewGuest(_ app: OmegaLivePackage.App, from presenter: UIViewController, publicURL: URL?) {
        if let source = publicURL, let link = OmegaLivePackage.publicHandoff(source) {
            let alert = UIAlertController(title: "Open in LiveContainer?",
                message: "\(app.name) · \(app.id)\n\n\(source.absoluteString)\n\nLiveContainer will download its own copy. The file on the server may change. Share the checked copy to use the exact IPA reviewed here.",
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Open Public Link", style: .default) { [weak presenter] _ in
                UIApplication.shared.open(link) { opened in
                    guard !opened, let presenter else { return cleanup(app.file) }
                    reviewGuest(app, from: presenter, publicURL: nil)
                }
            })
            alert.addAction(UIAlertAction(title: "Share Checked Copy", style: .default) { [weak presenter] _ in
                guard let presenter else { return cleanup(app.file) }
                reviewGuest(app, from: presenter, publicURL: nil)
            })
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in cleanup(app.file) })
            show(alert, from: presenter)
            return
        }
        let alert = UIAlertController(title: "Send \(app.name) to LiveContainer?",
            message: "\(app.id)\n\nChoose LiveContainer in the share sheet. If it’s missing, save to Files and use + in LiveContainer. Only share apps you trust. LiveContainer handles installation and permissions.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Share IPA", style: .default) { [weak presenter] _ in
            guard let presenter else { return cleanup(app.file) }
            let share = UIActivityViewController(activityItems: [app.file], applicationActivities: nil)
            share.popoverPresentationController?.sourceView = presenter.view
            share.popoverPresentationController?.sourceRect = CGRect(x: presenter.view.bounds.midX,
                y: presenter.view.bounds.midY, width: 1, height: 1)
            share.popoverPresentationController?.permittedArrowDirections = []
            share.completionWithItemsHandler = { _, completed, _, _ in
                // An extension may hand off a security-scoped bookmark before its
                // parent opens the file. Keep successful shares in temporary storage
                // through that read, then retire them on the next day's import.
                if !completed { cleanup(app.file) }
            }
            show(share, from: presenter)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in cleanup(app.file) })
        show(alert, from: presenter)
    }
}

@MainActor
private final class LiveContainerController: UITableViewController, UIDocumentPickerDelegate {
    private let install: (URL) -> Void
    private var installed = false
    private var shortcuts = OmegaLiveShortcuts()
    private typealias Shortcut = OmegaLiveShortcuts.Item

    init(nativeInstall: @escaping (URL) -> Void) {
        self.install = nativeInstall
        super.init(style: .insetGrouped)
    }
    required init?(coder: NSCoder) { fatalError("Use init(nativeInstall:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "LiveContainer"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
        let pull = UIRefreshControl()
        pull.addTarget(self, action: #selector(refresh), for: .valueChanged)
        refreshControl = pull
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: UIApplication.didBecomeActiveNotification, object: nil)
        refresh()
    }

    @objc private func refresh() {
        installed = OmegaLiveContainer.isInstalled
        shortcuts.reload()
        tableView.reloadData()
        refreshControl?.endRefreshing()
    }

    @objc private func done() { dismiss(animated: true) }

    override func numberOfSections(in tableView: UITableView) -> Int { 4 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return installed ? 3 : 1
        case 1: return shortcuts.items.count + 1
        default: return 2
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return installed ? "On This Device" : "Standalone App"
        case 1: return "Guest Shortcuts"
        case 2: return "Compatibility"
        default: return "From LiveContainer"
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0: return installed
            ? "Open LiveContainer to finish setup or launch an imported app."
            : "LiveContainer needs one native app slot. Apps installed with other tools may use slots that Omega Store can’t see."
        case 1: return shortcuts.items.isEmpty
            ? "In LiveContainer, hold an app and choose Add to Home Screen, then Copy Launch URL. Save it here to open the guest directly."
            : "Tap a shortcut to launch its guest. Tap the info button to edit it. Removing a shortcut leaves the guest and its data in LiveContainer."
        case 2: return "Guest apps may share access to data. Only import apps you trust. Omega Store keeps its signing identity and pairing record separate."
        default: return "LiveContainer is an independent open-source project. The nightly build is a prerelease. Automatic signing setup may be unavailable with Omega Store."
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        var content = cell.defaultContentConfiguration()
        let entry: (String, String, String?)
        switch (indexPath.section, indexPath.row) {
        case (0,0): entry = installed ? ("Open LiveContainer", "arrow.up.forward.app", nil)
            : ("Get LiveContainer", "arrow.down.circle", "Official nightly release")
        case (0,1): entry = ("Import IPA from Files", "folder", nil)
        case (0,2): entry = ("Import Public IPA Link", "link", nil)
        case (1, let row) where row < shortcuts.items.count:
            entry = (shortcuts.items[row].name, "play.circle", installed ? nil : "LiveContainer required")
            cell.accessoryType = .detailButton
            cell.accessibilityHint = "Opens the guest in LiveContainer."
        case (1,_):
            entry = ("Add Guest Shortcut", "plus.circle", nil)
            cell.accessibilityIdentifier = "omega.live.addShortcut"
        case (2,0): entry = ("Inside LiveContainer", "square.stack.3d.up", "Simple, self-contained apps that run in the foreground.")
        case (2,1): entry = ("Install on This Device", "iphone", "Omega LocSim, stores, VPNs and apps that rely on extensions or background services.")
        case (3,0): entry = ("Setup Guide", "book", nil)
        default: entry = ("Release Notes & Source", "safari", nil)
        }
        content.text = entry.0
        content.image = UIImage(systemName: entry.1)
        content.secondaryText = entry.2
        content.secondaryTextProperties.numberOfLines = 0
        content.textProperties.numberOfLines = 0
        content.imageProperties.tintColor = .systemBlue
        content.secondaryTextProperties.color = .secondaryLabel
        if indexPath.section == 2 {
            cell.selectionStyle = .none
        } else {
            content.textProperties.color = .systemBlue
            cell.accessibilityTraits.insert(.button)
        }
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? {
        indexPath.section == 2 ? nil : indexPath
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch (indexPath.section, indexPath.row) {
        case (0,0) where !installed:
            let alert = UIAlertController(title: "Check for a Free App Slot",
                message: "Free provisioning allows three active apps on this device. LiveContainer needs one slot. Count apps installed by Xcode and other stores too. If all three slots are in use, cancel and review your apps first.",
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Continue", style: .default) { [weak self] _ in
                guard let self else { return }
                OmegaLiveContainer.prepare(nil, from: self, installHost: self.install)
            })
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            present(alert, animated: true)
        case (0,0):
            UIApplication.shared.open(OmegaLivePackage.openURL) { [weak self] opened in
                if !opened { self?.refresh() }
            }
        case (0,1):
            let type = UTType(filenameExtension: "ipa") ?? .data
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [type], asCopy: true)
            picker.delegate = self
            present(picker, animated: true)
        case (0,2): enterLink()
        case (1, let row) where row < shortcuts.items.count: launch(shortcuts.items[row])
        case (1,_): edit(nil)
        case (3,0): UIApplication.shared.open(OmegaLivePackage.guideURL)
        default: UIApplication.shared.open(OmegaLivePackage.releaseURL)
        }
    }

    private func launch(_ item: Shortcut) {
        guard let url = OmegaLiveShortcuts.launchURL(item.url.absoluteString),
              UIApplication.shared.canOpenURL(url) else {
            refresh()
            return explain("Install LiveContainer to open saved guests. Your shortcuts remain on this device.")
        }
        UIApplication.shared.open(url) { [weak self] opened in
            guard !opened else { return }
            self?.refresh()
            self?.explain("LiveContainer couldn’t open this link. Copy a new launch URL from the guest and edit the shortcut.")
        }
    }

    private func explain(_ text: String) {
        let alert = UIAlertController(title: "Guest Shortcuts", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        OmegaLiveContainer.show(alert, from: self)
    }

    private func edit(_ original: Shortcut?, name: String? = nil, link: String? = nil, problem: String? = nil) {
        let editor = UIAlertController(title: original == nil ? "Add Guest Shortcut" : "Edit Guest Shortcut",
            message: problem ?? "In LiveContainer, hold the guest, choose Add to Home Screen and tap Copy Launch URL. Paste that link here.",
            preferredStyle: .alert)
        editor.addTextField { field in
            field.placeholder = "Guest name"
            field.accessibilityLabel = "Guest name"
            field.autocapitalizationType = .words
            field.text = name ?? original?.name
        }
        editor.addTextField { field in
            field.placeholder = "Launch URL"
            field.accessibilityLabel = "LiveContainer launch URL"
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.keyboardType = .URL
            field.text = link ?? original?.url.absoluteString
        }
        editor.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak editor] _ in
            guard let self, let fields = editor?.textFields, fields.count == 2 else { return }
            let label = fields[0].text ?? ""
            let url = fields[1].text ?? ""
            do {
                try self.shortcuts.save(label, link: url, replacing: original?.id)
                self.refresh()
            } catch {
                self.edit(original, name: label, link: url, problem: error.localizedDescription)
            }
        })
        if let original {
            editor.addAction(UIAlertAction(title: "Remove Shortcut", style: .destructive) { [weak self] _ in
                self?.remove(original)
            })
        }
        editor.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        OmegaLiveContainer.show(editor, from: self)
    }

    private func remove(_ item: Shortcut) {
        do {
            try shortcuts.remove(item.id)
            refresh()
        } catch { explain(error.localizedDescription) }
    }

    override func tableView(_ tableView: UITableView, accessoryButtonTappedForRowWith indexPath: IndexPath) {
        guard indexPath.section == 1, indexPath.row < shortcuts.items.count else { return }
        edit(shortcuts.items[indexPath.row])
    }

    override func tableView(_ tableView: UITableView,
                            trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.section == 1, indexPath.row < shortcuts.items.count else { return nil }
        let item = shortcuts.items[indexPath.row]
        let edit = UIContextualAction(style: .normal, title: "Edit") { [weak self] _, _, done in
            done(true)
            self?.edit(item)
        }
        edit.backgroundColor = .systemBlue
        let remove = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            done(true)
            self?.remove(item)
        }
        let config = UISwipeActionsConfiguration(actions: [remove, edit])
        config.performsFirstActionWithFullSwipe = false
        return config
    }

    private func enterLink() {
        let alert = UIAlertController(title: "Import Public IPA Link",
            message: "Enter a direct HTTPS link ending in .ipa. Don’t use private links, tokens or credentials.",
            preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "https://example.org/App.ipa"
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "Check IPA", style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            guard let value = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let url = URL(string: value), OmegaLivePackage.publicHandoff(url) != nil else {
                let failed = UIAlertController(title: "Use a Public IPA Link",
                    message: "Use an HTTPS address ending in .ipa without a query or fragment. For private files, choose Import IPA from Files.",
                    preferredStyle: .alert)
                failed.addAction(UIAlertAction(title: "OK", style: .default))
                OmegaLiveContainer.show(failed, from: self)
                return
            }
            OmegaLiveContainer.prepare(url, from: self, publicLink: true)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        OmegaLiveContainer.prepare(url, from: self)
    }
}
#endif
