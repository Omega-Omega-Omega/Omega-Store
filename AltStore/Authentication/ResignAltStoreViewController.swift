//
//  ResignAltStoreViewController.swift
//  AltStore
//
//  Created by Riley Testut on 10/26/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

@preconcurrency import UIKit
import SideSign

final class ResignAltStoreViewController: UIViewController
{
    var context: StandaloneOperationContext!
    var mismatchReason: CodeSignValidationReason?
    var isFreeTeam: Bool = false
    
    var completionHandler: ((Result<Void, Error>) -> Void)?
    
    @IBOutlet private var placeholderView: PlaceholderView!
    @IBOutlet private var reinstallButton: PillButton!
    
    override func viewDidLoad()
    {
        super.viewDidLoad()
        
        self.placeholderView.textLabel.isHidden = false
        self.placeholderView.textLabel.text = NSLocalizedString("Update the signature", comment: "")
        self.placeholderView.textLabel.font = .preferredFont(forTextStyle: .title2)
        self.placeholderView.textLabel.textColor = .label
        self.placeholderView.textLabel.accessibilityTraits.insert(.header)
        self.reinstallButton.tintColor = .systemBlue
        
        self.placeholderView.detailTextLabel.textAlignment = .natural
        self.placeholderView.detailTextLabel.textColor = .secondaryLabel
        
        let isFreeTeam = self.isFreeTeam
        let reason = self.mismatchReason ?? (isFreeTeam ? .freeAccountLimitRevoked : .revoked)
        debugLog("[ResignAltStoreViewController] Displaying Resign SideStore Now screen (mismatchReason: \(reason)).")
        let reasonText: String
        
        switch reason {
            case .expired:
                reasonText = NSLocalizedString("The signing certificate used to install Omega Store has expired.", comment: "")
            case .revoked:
                reasonText = NSLocalizedString("The signing certificate used to install Omega Store was revoked on the Apple Developer portal.", comment: "")
            case .freeAccountLimitRevoked:
                reasonText = NSLocalizedString("The certificate used to install Omega Store is no longer active on your personal team.", comment: "")
            case .differentAccount:
                reasonText = NSLocalizedString("Your Apple Account has changed.", comment: "")
            case .differentTeam:
                reasonText = NSLocalizedString("The active developer team has changed.", comment: "")
            case .privateKeyLost:
                reasonText = NSLocalizedString("The private key for the active signing certificate is missing from this device's keychain.", comment: "")
            case .externalSigner:
                reasonText = NSLocalizedString("Another signing tool installed this copy of Omega Store.", comment: "")
            case .missingProfile:
                reasonText = NSLocalizedString("The provisioning profile for Omega Store is missing or invalid.", comment: "")
            case .missingCertificate:
                reasonText = NSLocalizedString("The signing certificate could not be extracted from Omega Store's binary.", comment: "")
        }
        
        let buttonTitle = NSLocalizedString("Re-sign Omega Store", comment: "")
        self.reinstallButton.setTitle(buttonTitle, for: .normal)
        self.reinstallButton.fontSize = 15
        
        let instructions = NSLocalizedString("Reinstall Omega Store with the new certificate to keep refreshing apps. Omega Store will close during installation. Reopen it once installation finishes.", comment: "")
        self.placeholderView.detailTextLabel.text = "\(reasonText)\n\n\(instructions)"
        self.placeholderView.stackView.spacing = 16

        #if !os(tvOS)
        // Keep the two choices reachable even when the explanatory text needs scrolling.
        guard let buttons = reinstallButton.superview else { return }
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        placeholderView.removeFromSuperview()
        scroll.addSubview(placeholderView)
        let height = placeholderView.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        height.priority = .defaultLow
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -12),
            placeholderView.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            placeholderView.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            placeholderView.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            placeholderView.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            placeholderView.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            placeholderView.stackView.topAnchor.constraint(greaterThanOrEqualTo: placeholderView.topAnchor, constant: 16),
            placeholderView.bottomAnchor.constraint(greaterThanOrEqualTo: placeholderView.stackView.bottomAnchor, constant: 16),
            height
        ])
        #endif
    }
}

private extension ResignAltStoreViewController
{
    @IBAction func resignAltStore(_ sender: PillButton)
    {
        guard let altStore = InstalledApp.fetchAltStore(in: DatabaseManager.shared.viewContext) else { return }
                
        func refresh()
        {
            sender.isIndicatingActivity = true
            
            if let progress = AppManager.shared.installationProgress(for: altStore)
            {
                // Cancel pending AltStore installation so we can start a new one.
                progress.cancel()
            }
                        
            // Install, _not_ refresh, to ensure we are installing with a non-revoked certificate.
            let group = AppManager.shared.install(.app(altStore), presentingViewController: self, context: self.context) { (result) in
                switch result
                {
                case .success: self.completionHandler?(.success(()))
                case .failure(let error as NSError):
                    DispatchQueue.main.async {
                        sender.progress = nil
                        sender.isIndicatingActivity = false
                        
                        if error is CancellationError || (error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError) {
                            debugLog("[ResignAltStoreViewController] Operation cancelled. Auto-dismissing Resign SideStore Now screen.")
                            self.context?.error = OperationError.cancelled
                            self.completionHandler?(.failure(OperationError.cancelled))
                            self.dismiss(animated: true, completion: nil)
                            return
                        }
                        
                        let alertController = UIAlertController(title: NSLocalizedString("Failed to Resign Omega Store", comment: ""), message: error.localizedFailureReason ?? error.localizedDescription, preferredStyle: .alert)
                        alertController.addAction(UIAlertAction(title: NSLocalizedString("Try Again", comment: ""), style: .default, handler: { (action) in
                            refresh()
                        }))
                        alertController.addAction(UIAlertAction(title: NSLocalizedString("Resign Later", comment: ""), style: .cancel, handler: { (action) in
                            self.completionHandler?(.failure(error))
                        }))
                        
                        self.present(alertController, animated: true, completion: nil)
                    }
                }
            }
            
            sender.progress = group.progress
        }
        
        refresh()
    }
    
    @IBAction func cancel(_ sender: UIButton)
    {
        self.completionHandler?(.failure(OperationError.cancelled))
    }
}
