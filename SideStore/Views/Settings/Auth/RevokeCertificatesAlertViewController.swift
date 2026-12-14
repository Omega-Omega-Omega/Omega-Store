//
//  RevokeCertificatesAlertViewController.swift
//  SideStore
//
//  Created by Magesh K on 11/8/26.
//  Copyright © 2026 SideStore. All rights reserved.
//

import UIKit
import SideSign

/// Selection is a review step only. No certificate starts selected, including
/// on personal teams. The next alert names the exact changes before submission.
final class RevokeCertificatesAlertViewController: UITableViewController {
    private let certificates: [ALTX509Certificate]
    private var selectedSerials = Set<String>()
    var onDecision: ((RevokeDecision?) -> Void)?

    init(certificates: [ALTX509Certificate]) {
        self.certificates = certificates
        #if os(tvOS)
        super.init(style: .grouped)
        #else
        super.init(style: .insetGrouped)
        #endif
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = NSLocalizedString("Signing Certificates", comment: "")
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: NSLocalizedString("Review", comment: ""),
                                                           style: .plain, target: self, action: #selector(review))
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 88
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        certificates.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        NSLocalizedString("Optional revocation", comment: "")
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        NSLocalizedString("Omega Store couldn’t find a matching signing key. To reuse a certificate, cancel and import its .p12 file in Settings → Certificate Management.\n\nLeave every row unchecked to request a new certificate without asking Apple to revoke any. Select only certificates you intend to revoke. You’ll review your choices before anything changes.", comment: "")
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cert = certificates[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "SigningIdentity")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "SigningIdentity")
        let selected = selectedSerials.contains(cert.serialNumber)
        cell.textLabel?.text = cert.machineName ?? cert.name
        cell.textLabel?.numberOfLines = 0
        cell.textLabel?.font = .preferredFont(forTextStyle: .headline)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        let expiry = DateFormatter.localizedString(from: cert.expiryDate, dateStyle: .medium, timeStyle: .none)
        cell.detailTextLabel?.text = "\(cert.serialNumber)\nExpires \(expiry)"
        cell.detailTextLabel?.numberOfLines = 0
        cell.detailTextLabel?.font = .preferredFont(forTextStyle: .footnote)
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        cell.accessoryType = selected ? .checkmark : .none
        cell.tintColor = .systemRed
        cell.accessibilityTraits = selected ? [.button, .selected] : .button
        cell.accessibilityValue = selected ? "Selected for revocation" : "Keep certificate"
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        let serial = certificates[indexPath.row].serialNumber
        if !selectedSerials.insert(serial).inserted { selectedSerials.remove(serial) }
        tableView.reloadRows(at: [indexPath], with: .none)
    }

    @objc private func cancel() { finish(nil) }

    @objc private func review() {
        let selected = certificates.filter { selectedSerials.contains($0.serialNumber) }
        finish(selected.isEmpty ? .keepExisting : .revokeSelected(selected))
    }

    private func finish(_ decision: RevokeDecision?) {
        guard let onDecision else { return }
        self.onDecision = nil
        dismiss(animated: true) { onDecision(decision) }
    }
}
