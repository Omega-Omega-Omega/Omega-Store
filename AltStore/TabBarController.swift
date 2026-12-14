//
//  TabBarController.swift
//  AltStore
//
//  Created by Riley Testut on 9/19/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

@preconcurrency import UIKit
import SwiftUI
import SideSign

extension TabBarController
{
    private enum Tab: Int, CaseIterable
    {
        case today
        case browse
        case sources
        case myApps
        case settings
    }
}

final class TabBarController: UITabBarController
{
    private var initialSegue: (identifier: String, sender: Any?)?
    
    private var _viewDidAppear = false
    
    private let library = OmegaLibrary()
    private var news: UIViewController?
    private var advanced: UINavigationController?
    private var sourcesViewController: SourcesViewController!
    
    required init?(coder aDecoder: NSCoder)
    {
        super.init(coder: aDecoder)
        
        NotificationCenter.default.addObserver(self, selector: #selector(TabBarController.importApp(_:)), name: AppDelegate.importAppDeepLinkNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(TabBarController.presentSources(_:)), name: AppDelegate.addSourceDeepLinkNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(TabBarController.openErrorLog(_:)), name: ToastView.openErrorLogNotification, object: nil)
    }
    
    override func viewDidLoad() 
    {
        super.viewDidLoad()
        debugLog("[TabBarController] viewDidLoad()")
        
        NotificationCenter.default.addObserver(self, selector: #selector(openRenewal), name: .omegaOpenRenewal, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(installBundled), name: .omegaInstallLocSim, object: nil)
        // The storyboard keeps the upstream controllers and their complete
        // install, search, deep link and update flows.
        guard let tabs = viewControllers, tabs.count == 5,
              let sources = tabs[1] as? UINavigationController else { return }
        sourcesViewController = sources.viewControllers.first as? SourcesViewController
        news = tabs[0]
        library.perform = { [weak self] action in self?.route(action) }
        if let myApps = (tabs[3] as? UINavigationController)?.viewControllers.first as? MyAppsViewController {
            myApps.omegaSetup = { [weak self] in self?.route(.setup) }
        }
        OmegaLiveContainer.showHub = { [weak self] in self?.route(.liveContainer) }
        OmegaLiveContainer.slotSnapshot = {
            let active = InstalledApp.fetchActiveApps(in: DatabaseManager.shared.viewContext)
            let defaults = UserDefaults.standard
            // Only the apps tracked by this Store are visible. Missing records
            // (e.g. an app signed elsewhere) can reduce the real availability.
            return OmegaLiveSlots(
                limit: defaults.isAppLimitDisabled ? nil : defaults.activeAppsLimit,
                active: active.filter { $0.team?.type != .individual && $0.team?.type != .organization }
                    .map { ($0.bundleIdentifier, $0.requiredActiveSlots) }
            )
        }
        let today = UIHostingController(rootView: OmegaToday(library: library))
        today.title = "Today"
        let account = UIBarButtonItem(image: UIImage(systemName: "person.crop.circle"), primaryAction: UIAction { [weak self] _ in
            self?.route(.setup)
        })
        account.accessibilityLabel = "Device setup and Apple Account"
        account.accessibilityIdentifier = "omega.account"
        today.navigationItem.rightBarButtonItem = account
        let home = UINavigationController(rootViewController: today)
        home.navigationBar.prefersLargeTitles = true
        advanced = tabs[4] as? UINavigationController
        let settings = UIHostingController(rootView: OmegaSettings(library: library))
        let catalog = OmegaBrowse(library: library) { [weak self] app in
            guard let nav = self?.selectedViewController as? UINavigationController else { return }
            nav.pushViewController(AppViewController.makeAppViewController(app: app), animated: !UIAccessibility.isReduceMotionEnabled)
        }
        let browser = UIHostingController(rootView: catalog.environment(\.managedObjectContext, DatabaseManager.shared.viewContext))
        browser.title = "Browse"
        let search = UISearchController(searchResultsController: nil)
        search.obscuresBackgroundDuringPresentation = false
        search.searchResultsUpdater = self
        search.searchBar.placeholder = "Apps, developers, sources"
        browser.navigationItem.searchController = search
        browser.navigationItem.hidesSearchBarWhenScrolling = false
        browser.definesPresentationContext = true
        let browse = UINavigationController(rootViewController: browser)
        browse.navigationBar.prefersLargeTitles = true
        let ordered = [home, browse, sources, tabs[3], settings]
        let labels = [("Today", "doc.text.image"), ("Browse", "square.grid.2x2"), ("Sources", "square.stack.3d.up"),
                      ("My Apps", "square.and.arrow.down"), ("Settings", "gearshape")]
        for (controller, label) in zip(ordered, labels) {
            controller.tabBarItem = UITabBarItem(title: label.0, image: UIImage(systemName: label.1),
                                               selectedImage: UIImage(systemName: label.1 + ".fill"))
        }
        setViewControllers(ordered, animated: false)
        selectedIndex = Tab.today.rawValue
        tabBar.tintColor = .altPrimary
    }

    @objc private func openRenewal() {
        guard _viewDidAppear, viewIfLoaded?.window != nil else { return }
        route(.renewal)
    }
    @objc private func installBundled() { route(.getBundled) }

    private func route(_ action: OmegaAction) {
        guard let tabs = viewControllers,
              let today = tabs[Tab.today.rawValue] as? UINavigationController,
              let apps = tabs[Tab.myApps.rawValue] as? UINavigationController,
              let manager = apps.viewControllers.first as? MyAppsViewController else { return }
        switch action {
        case .detail:
            let detail = UIHostingController(rootView: LocSimDetail(library: library))
            detail.navigationItem.largeTitleDisplayMode = .never
            let current = selectedViewController as? UINavigationController ?? today
            current.pushViewController(detail, animated: !UIAccessibility.isReduceMotionEnabled)
        case .get:
            if library.isOriginalBuild && library.installedVersion != nil { route(.library); return }
            if let url = library.installedURL {
                UIApplication.shared.open(url) { [weak self] opened in
                    if !opened { self?.route(.library) }
                }
            } else { route(.getBundled) }
        case .getBundled:
            guard !library.preparing else { return }
            guard #available(iOS 17.4, *) else {
                let alert = UIAlertController(title: "A newer system is required",
                    message: "Omega LocSim 3.5.0 requires iOS or iPadOS 17.4 or later.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
                return
            }
            library.reload()
            guard library.paired, library.signedIn else { route(.setup); return }
            let updating = library.installedVersion != nil
            let action = updating ? "Update" : "Install"
            let edition = OmegaCatalog.personal
                ? "Personal edition • " + OmegaCatalog.version
                : "Public edition • " + OmegaCatalog.version + "\nRequires a pairing file. Replacing a personal copy removes its built-in pairing tool."
            let message = edition + "\n\nLocSim needs device services. A copy signed by this team will be updated in place.\n\n"
                + OmegaLiveContainer.nativeSummary(for: OmegaCatalog.locSimID)
            let alert = UIAlertController(title: action + " Omega LocSim?", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: action, style: .default) { [weak self] _ in self?.prepareInstall() })
            present(alert, animated: true)
        case .setup:
            guard presentedViewController == nil else { return }
            let setup = UIHostingController(rootView: OnboardingView(onFinish: { [weak self] in
                self?.dismiss(animated: true) { self?.library.reload() }
            }, onInstallLocSim: { [weak self] in
                self?.dismiss(animated: true) { self?.route(.getBundled) }
            }))
            setup.sheetPresentationController?.prefersGrabberVisible = true
            present(setup, animated: true)
        case .renewal:
            guard presentedViewController == nil else { return }
            let settings = UIHostingController(rootView: NavigationView {
                OmegaRenewalSettings().toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        SwiftUI.Button("Done") { [weak self] in
                            self?.dismiss(animated: true) { self?.library.reload() }
                        }
                    }
                }
            }.navigationViewStyle(.stack))
            settings.sheetPresentationController?.prefersGrabberVisible = true
            present(settings, animated: true) {
                OmegaRenewal.shared.pendingReview = false
            }
        case .liveContainer:
            guard presentedViewController == nil else { return }
            OmegaLiveContainer.present(from: self) { [weak self, weak manager] url in
                guard let self, let manager else { OmegaLiveContainer.cleanup(url); return }
                self.route(.library)
                manager.omegaInstallHost(url)
            }
        case .library, .importIPA, .refresh:
            apps.popToRootViewController(animated: false)
            selectedIndex = Tab.myApps.rawValue
            manager.loadViewIfNeeded()
            if action == .importIPA { DispatchQueue.main.async { manager.omegaChooseIPA() } }
            if action == .refresh {
                library.reload()
                if library.paired && library.signedIn { manager.omegaRefresh() }
                else { route(.setup) }
            }
        case .addSource:
            sourcesViewController.navigationController?.popToRootViewController(animated: false)
            selectedIndex = Tab.sources.rawValue
            sourcesViewController.loadViewIfNeeded()
            DispatchQueue.main.async { [weak self] in self?.sourcesViewController.performSegue(withIdentifier: "addSource", sender: nil) }
        case .news:
            guard let navigation = news as? UINavigationController, let root = navigation.viewControllers.first else { return }
            root.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
                self?.dismiss(animated: true)
            })
            present(navigation, animated: true)
        case .advanced:
            guard let advanced, advanced.presentingViewController == nil,
                  let root = advanced.viewControllers.first else { return }
            root.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
                self?.dismiss(animated: true) { self?.library.reload() }
            })
            present(advanced, animated: true)
        }
    }

    private func prepareInstall() {
        guard !library.preparing else { return }
        if !OmegaSigningView.ready && !OmegaSignedLocSim.available {
            OmegaSigningView.prepare(from: self, cancel: {}) { [weak self] in self?.prepareInstall() }
            return
        }
        library.preparing = true
        if OmegaSignedLocSim.available && !OmegaSigningView.ready {
            installSignedLocSim()
            return
        }
        Task { @MainActor in
            do {
                let url = try await Task.detached(priority: .userInitiated) { try OmegaCatalog.stage() }.value
                let cleanup = { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
                guard let nav = viewControllers?[Tab.myApps.rawValue] as? UINavigationController,
                      let apps = nav.viewControllers.first as? MyAppsViewController, presentedViewController == nil else {
                    _ = cleanup()
                    library.preparing = false
                    return
                }
                route(.library)
                apps.omegaInstall(url) { [weak library = self.library] in
                    _ = cleanup()
                    library?.preparing = false
                    library?.reload()
                }
            } catch {
                library.preparing = false
                let alert = UIAlertController(title: "Cannot Install", message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            }
        }
    }

    private func installSignedLocSim() {
        let progress = UIAlertController(title: "Installing Omega LocSim", message: "Keep the local VPN connected while Omega Store checks the signature and renews the app.", preferredStyle: .alert)
        present(progress, animated: true)
        Task { @MainActor in
            let message: String
            let title: String
            do {
                let expiry = try await OmegaSignedLocSim.install()
                title = "Omega LocSim installed"
                message = "Expires " + expiry.formatted(date: .abbreviated, time: .shortened) + ". Refresh both apps in My Apps."
                OmegaSignedLocSim.report("locsim-complete")
            } catch {
                title = "Check Omega LocSim"
                message = error.localizedDescription
                OmegaSignedLocSim.report("locsim-failed")
            }
            library.preparing = false
            library.reload()
            progress.dismiss(animated: true) { [weak self] in
                guard let self else { return }
                self.route(.library)
                let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Done", style: .default))
                self.present(alert, animated: true)
            }
        }
    }

    override func viewDidAppear(_ animated: Bool)
    {
        super.viewDidAppear(animated)
        debugLog("[TabBarController] viewDidAppear() — TabBarController is now visible")
        
        let firstAppearance = !_viewDidAppear
        _viewDidAppear = true
#if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--omega-qa-certificate-limit") {
            guard firstAppearance else { return }
            Task { @MainActor in
                let error = DeveloperPortalError.tooManyCertificates(cause: "Pending certificate request")
                guard let reason = OmegaSigningReason.recovery(for: error), reason == .limit else { return }
                let team = ALTTeam(identifier: "XYZ0123456", name: "Simulator Team", type: .free)
                do {
                    let result = try await OmegaSigningRecovery.present(reason: reason, team: team, from: self)
                    if result == nil {
                        self.tabBar.accessibilityIdentifier = "omega.qa.certificateDeferred"
                    }
                } catch {
                    assertionFailure("Could not present certificate recovery: \(error)")
                }
            }
            return
        }
#endif
        if firstAppearance {
            Task { await OmegaRenewal.shared.foreground() }
        }
        if OmegaRenewal.shared.pendingReview { openRenewal() }
        if firstAppearance && OmegaSetupCheck.requested {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                guard let self, self.presentedViewController == nil else { return }
                // A local developer launch can exercise the signed companion
                // once. No URL, imported file or third-party app can select it.
                if ProcessInfo.processInfo.arguments.contains("--omega-apply-locsim"),
                   OmegaSignedLocSim.available, AuthManager.shared.isAuthenticated,
                   CertificateManager.shared.activeCertificate == nil,
                   !InstalledApp.fetchActiveApps(in: DatabaseManager.shared.viewContext)
                      .contains(where: { $0.bundleIdentifier == OmegaCatalog.locSimID }) {
                    self.prepareInstall()
                } else { self.route(.setup) }
            }
        }
        
        if let (identifier, sender) = self.initialSegue
        {
            self.initialSegue = nil
            self.performSegue(withIdentifier: identifier, sender: sender)
        }
    }
    
    override func performSegue(withIdentifier identifier: String, sender: Any?)
    {
        guard _viewDidAppear else {
            self.initialSegue = (identifier, sender)
            return
        }
        
        super.performSegue(withIdentifier: identifier, sender: sender)
    }
}

extension TabBarController
{
    @objc func presentSources(_ sender: Any)
    {
        if let presentedViewController = self.presentedViewController
        {
            presentedViewController.dismiss(animated: true) {
                self.presentSources(sender)
            }
            
            return
        }
                
        if let notification = (sender as? Notification), let sourceURL = notification.userInfo?[AppDelegate.addSourceDeepLinkURLKey] as? URL
        {
            self.sourcesViewController?.deepLinkSourceURL = sourceURL
        }
        
        self.selectedIndex = Tab.sources.rawValue
    }
}

private extension TabBarController
{
    @objc func importApp(_ notification: Notification)
    {
        self.selectedIndex = Tab.myApps.rawValue
    }

    @objc func openErrorLog(_ notification: Notification)
    {
        self.selectedIndex = Tab.settings.rawValue
        route(.advanced)
    }
}

extension TabBarController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        library.query = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
