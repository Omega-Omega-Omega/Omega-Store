//
//  AuthenticationViewController.swift
//  AltStore
//
//  Created by Riley Testut on 9/5/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

@preconcurrency import UIKit

import SideSign
import AnisetteKit

final class AuthenticationViewController: UIViewController
{
    var authenticationHandler: ((String, String, @escaping (Result<(ALTAccount, ALTAppleAPISession), Error>) -> Void) -> Void)?
    var completionHandler: (((ALTAccount, ALTAppleAPISession, String)?) -> Void)?
    
    private let failureLabel = UILabel()
    private var submitting = false
    
    @IBOutlet private var appleIDTextField: UITextField!
    @IBOutlet private var passwordTextField: UITextField!
    @IBOutlet private var signInButton: UIButton!
    
    @IBOutlet private var appleIDBackgroundView: UIView!
    @IBOutlet private var passwordBackgroundView: UIView!
    
    @IBOutlet private var scrollView: UIScrollView!
    @IBOutlet private var contentStackView: UIStackView!
    
    override func viewDidLoad()
    {
        super.viewDidLoad()
        
        // Neither local verification nor Loader needs the remote server list.
        Task {
            guard !UserDefaults.standard.bool(forKey: OmegaVerification.setting),
                  !UserDefaults.standard.useOnDeviceAnisette else { return }
            if await AnisetteServersManager.shared.getActiveServerURLs().isEmpty {
                let sourceURL = UserDefaults.standard.menuAnisetteList
                do {
                    _ = try await AnisetteServersManager.shared.syncWithRemote(sourceURLString: sourceURL, forceRemote: true)
                    debugLog("AuthenticationViewController: Server list refreshed.")
                } catch {
                    debugLog("AuthenticationViewController: Server list refresh failed.")
                }
            }
        }
        
        for view in [self.appleIDBackgroundView!, self.passwordBackgroundView!, self.signInButton!]
        {
            #if !os(tvOS)
            view.clipsToBounds = true
            #endif
            view.layer.cornerRadius = 16
        }

        #if !os(tvOS)
        view.tintColor = .systemBlue
        appleIDTextField.accessibilityLabel = NSLocalizedString("Apple Account", comment: "")
        passwordTextField.accessibilityLabel = NSLocalizedString("Password", comment: "")
        for field in [appleIDTextField!, passwordTextField!] {
            field.font = .preferredFont(forTextStyle: .body)
            field.adjustsFontForContentSizeCategory = true
            field.textColor = .label
            field.tintColor = .systemBlue
        }
        appleIDTextField.accessibilityIdentifier = "omega.account"
        passwordTextField.accessibilityIdentifier = "omega.password"
        signInButton.accessibilityIdentifier = "omega.submit"
        appleIDTextField.clearButtonMode = .whileEditing
        appleIDBackgroundView.layer.cornerCurve = .continuous
        passwordBackgroundView.layer.cornerCurve = .continuous
        var button = UIButton.Configuration.filled()
        button.title = NSLocalizedString("Sign In", comment: "")
        button.buttonSize = .large
        button.cornerStyle = .capsule
        signInButton.layer.cornerRadius = 0
        signInButton.clipsToBounds = false
        signInButton.backgroundColor = .clear
        signInButton.configuration = button
        // The native scroll view can reveal the focused field above the keyboard.
        for constraint in view.constraints where constraint.secondItem === scrollView && constraint.secondAttribute == .bottom {
            constraint.isActive = false
        }
        scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor).isActive = true
        scrollView.keyboardDismissMode = .interactive
        let badge = UIImageView(image: UIImage(named: "OmegaBadge"))
        badge.contentMode = .scaleAspectFit
        badge.clipsToBounds = true
        badge.layer.cornerRadius = 16
        badge.layer.cornerCurve = .continuous
        badge.isAccessibilityElement = false
        if let heading = contentStackView.arrangedSubviews.first as? UIStackView {
            heading.alignment = .center
            for case let label as UILabel in heading.arrangedSubviews {
                label.textAlignment = .center
            }
            (heading.arrangedSubviews.first as? UILabel)?.accessibilityTraits.insert(.header)
            heading.insertArrangedSubview(badge, at: 0)
            badge.widthAnchor.constraint(equalToConstant: 68).isActive = true
            badge.heightAnchor.constraint(equalToConstant: 68).isActive = true
            heading.setCustomSpacing(16, after: badge)
        }
        #endif

        // Inline status moves with the form, even with the keyboard or large type.
        failureLabel.accessibilityIdentifier = "omega.signInError"
        failureLabel.numberOfLines = 0
        failureLabel.font = .preferredFont(forTextStyle: .subheadline)
        failureLabel.adjustsFontForContentSizeCategory = true
        failureLabel.textColor = .label
        failureLabel.isHidden = true
        if let form = signInButton.superview as? UIStackView,
           let index = form.arrangedSubviews.firstIndex(of: signInButton) {
            form.insertArrangedSubview(failureLabel, at: index)
        } else {
            contentStackView.addArrangedSubview(failureLabel)
        }

        self.appleIDTextField.autocapitalizationType = .none
        self.appleIDTextField.autocorrectionType = .no
        self.appleIDTextField.spellCheckingType = .no
        self.appleIDTextField.smartQuotesType = .no
        self.appleIDTextField.smartDashesType = .no
        self.appleIDTextField.smartInsertDeleteType = .no
        self.appleIDTextField.keyboardType = .emailAddress
        self.appleIDTextField.textContentType = .username

        self.passwordTextField.autocapitalizationType = .none
        self.passwordTextField.autocorrectionType = .no
        self.passwordTextField.spellCheckingType = .no
        self.passwordTextField.smartQuotesType = .no
        self.passwordTextField.smartDashesType = .no
        self.passwordTextField.smartInsertDeleteType = .no
        self.passwordTextField.textContentType = .password
        self.passwordTextField.isSecureTextEntry = true

        #if os(tvOS)
        self.appleIDBackgroundView.backgroundColor = .clear
        self.passwordBackgroundView.backgroundColor = .clear
        self.appleIDBackgroundView.isUserInteractionEnabled = true
        self.passwordBackgroundView.isUserInteractionEnabled = true
        self.appleIDTextField.borderStyle = .roundedRect
        self.passwordTextField.borderStyle = .roundedRect
        #endif

        if UIScreen.main.isExtraCompactHeight
        {
            self.contentStackView.spacing = 20
        }
        
        self.appleIDTextField.delegate = self
        self.passwordTextField.delegate = self

        for field in [appleIDTextField!, passwordTextField!] {
            field.addTarget(self, action: #selector(textFieldDidChangeText), for: .editingChanged)
        }
        update()
    }

    #if DEBUG && targetEnvironment(simulator)
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if ProcessInfo.processInfo.arguments.contains("--omega-qa-signin-failure") {
            showFailure(AnisetteKit.AnisetteError.adiError(code: -45063, description: "mock-response"))
        }
    }
    #endif

    override var keyCommands: [UIKeyCommand]? {
        return [
            UIKeyCommand(input: "\t", modifierFlags: [], action: #selector(handleTabKey(_:))),
            UIKeyCommand(input: "\t", modifierFlags: .shift, action: #selector(handleShiftTabKey(_:)))
        ]
    }

    @objc private func handleTabKey(_ command: UIKeyCommand) {
        if self.appleIDTextField.isFirstResponder {
            self.passwordTextField.becomeFirstResponder()
        } else if self.passwordTextField.isFirstResponder {
            self.appleIDTextField.becomeFirstResponder()
        }
    }

    @objc private func handleShiftTabKey(_ command: UIKeyCommand) {
        if self.passwordTextField.isFirstResponder {
            self.appleIDTextField.becomeFirstResponder()
        } else if self.appleIDTextField.isFirstResponder {
            self.passwordTextField.becomeFirstResponder()
        }
    }
}

private extension AuthenticationViewController
{
    func update()
    {
        appleIDTextField.isEnabled = !submitting
        passwordTextField.isEnabled = !submitting
        signInButton.isEnabled = !submitting && validate() != nil
        // Closing a submitted form would leave the operation waiting for a response.
        navigationItem.leftBarButtonItem?.isEnabled = !submitting
        #if os(tvOS)
        signInButton.isIndicatingActivity = submitting
        #else
        signInButton.configuration?.showsActivityIndicator = submitting
        signInButton.configuration?.title = submitting ? NSLocalizedString("Signing In…", comment: "") : NSLocalizedString("Sign In", comment: "")
        #endif
    }

    func showFailure(_ error: Error) {
        let loader = UserDefaults.standard.bool(forKey: OmegaVerification.setting)
        guard let text = OmegaAccountNotice.message(for: error, loader: loader) else { return }
        failureLabel.text = text
        failureLabel.isHidden = false
        view.layoutIfNeeded()
        let status = failureLabel.convert(failureLabel.bounds, to: scrollView)
        scrollView.scrollRectToVisible(status.insetBy(dx: 0, dy: -12), animated: false)
        UIAccessibility.post(notification: .layoutChanged, argument: failureLabel)
    }

    func validate() -> (String, String)?
    {
        guard
            let emailAddress = self.appleIDTextField.text?.trimmingCharacters(in: .whitespacesAndNewlines), !emailAddress.isEmpty,
            let password = self.passwordTextField.text, !password.isEmpty
        else { return nil }
        
        return (emailAddress, password)
    }
}

private extension AuthenticationViewController
{
    @IBAction func authenticate()
    {
        guard !submitting, let authenticate = authenticationHandler,
              let (emailAddress, password) = validate() else { return }

        view.endEditing(true)
        failureLabel.isHidden = true
        submitting = true
        update()

        authenticate(emailAddress, password) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.passwordTextField.text = nil
                switch result {
                case .failure(let error):
                    self.submitting = false
                    self.update()
                    self.showFailure(error)
                case .success(let (account, session)):
                    self.appleIDTextField.text = nil
                    #if os(tvOS)
                    self.signInButton.isIndicatingActivity = false
                    #else
                    self.signInButton.configuration?.showsActivityIndicator = false
                    self.signInButton.configuration?.title = NSLocalizedString("Signed In", comment: "")
                    self.signInButton.configuration?.image = UIImage(systemName: "checkmark.circle.fill")
                    self.signInButton.configuration?.imagePadding = 6
                    #endif
                    self.completionHandler?((account, session, password))
                }
            }
        }
    }

    @IBAction func cancel(_ sender: UIBarButtonItem)
    {
        guard !submitting else { return }
        passwordTextField.text = nil
        appleIDTextField.text = nil
        let complete = completionHandler
        dismiss(animated: true) { complete?(nil) }
    }
}

extension AuthenticationViewController: UITextFieldDelegate
{
    func textFieldShouldReturn(_ textField: UITextField) -> Bool
    {
        switch textField
        {
        case self.appleIDTextField: self.passwordTextField.becomeFirstResponder()
        case self.passwordTextField: self.authenticate()
        default: break
        }

        return false
    }

    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool
    {
        if string == "\t"
        {
            switch textField
            {
            case self.appleIDTextField: self.passwordTextField.becomeFirstResponder()
            case self.passwordTextField: self.appleIDTextField.becomeFirstResponder()
            default: break
            }
            return false
        }
        return true
    }
    
    func textFieldDidBeginEditing(_ textField: UITextField)
    {
        let field = textField.convert(textField.bounds, to: scrollView)
        scrollView.scrollRectToVisible(field.insetBy(dx: 0, dy: -12), animated: false)
    }
}

extension AuthenticationViewController
{
    @objc private func textFieldDidChangeText()
    {
        failureLabel.isHidden = true
        update()
    }

    #if os(tvOS)
    @objc private func focusAppleID()
    {
        self.appleIDTextField.becomeFirstResponder()
    }
    
    @objc private func focusPassword()
    {
        self.passwordTextField.becomeFirstResponder()
    }
    #endif
}

/// Provider errors can contain raw responses or private account identifiers.
/// Only present recognized failure categories and the next safe action.
enum OmegaAccountNotice {
    static func message(for error: Error, loader: Bool) -> String? {
        let recovery = loader
            ? "Try again later, or tap Close and choose “Use Standard Verification” in setup."
            : "Try again later, or tap Close and review “Use Loader Verification” in setup."
        switch error {
        case DeveloperPortalError.userCancelled, is CancellationError:
            return nil
        case DeveloperPortalError.accountRepairRequired:
            return "Finish verifying your account with Apple, then sign in again."
        case DeveloperPortalError.incorrectCredentials:
            return "Check your password and make sure you’re using the same Apple Account you used to install Omega Store."
        case DeveloperPortalError.appSpecificPasswordRequired:
            return "Apple requires an app-specific password for this account."
        case DeveloperPortalError.incorrectVerificationCode, DeveloperPortalError.invalid2FAResponse:
            return "Apple couldn’t verify the code. Sign in again and use the latest code."
        case DeveloperPortalError.tooManyAttempts:
            return "Apple has paused sign-in after too many attempts. Wait before trying again."
        case AnisetteKit.AnisetteError.adiError(-45063, _):
            return "A verification session is still pending. " + recovery
        case AnisetteKit.AnisetteError.httpError(503, _), SideSign.AnisetteError.badServerResponse(503, _):
            return "The verification service is temporarily unavailable. " + recovery
        case is AnisetteKit.AnisetteError, is SideSign.AnisetteError, DeveloperPortalError.invalidAnisetteData:
            return "Device verification couldn’t finish. " + recovery
        case is URLError:
            return "Couldn’t connect. Check your internet connection and try again."
        default:
            return "Couldn’t sign in. Check your connection and try again later."
        }
    }
}
