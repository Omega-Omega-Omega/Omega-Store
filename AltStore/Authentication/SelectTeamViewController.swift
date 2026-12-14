//
//  SelectTeamViewController.swift
//  AltStore
//
//  Created by Megarushing on 4/26/21.
//  Copyright © 2021 Riley Testut. All rights reserved.
//

@preconcurrency import UIKit
import SideSign

final class SelectTeamViewController: UITableViewController
{
    public var teams: [ALTTeam]?
    public var completionHandler: ((Result<ALTTeam, Swift.Error>)  -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        #if !os(tvOS)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 60
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
            self?.finish(.failure(OperationError.cancelled))
        })
        #endif
    }

    private func finish(_ result: Result<ALTTeam, Error>) {
        // The presenting sign-in flow waits on a single checked continuation.
        guard let completion = completionHandler else { return }
        completionHandler = nil
        tableView.allowsSelection = false
        navigationItem.rightBarButtonItem?.isEnabled = false
        completion(result)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        teams?.count ?? 0
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard let teams, teams.indices.contains(indexPath.row) else { return }
        tableView.deselectRow(at: indexPath, animated: true)
        finish(.success(teams[indexPath.row]))
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "TeamCell", for: indexPath)
        guard let teams, teams.indices.contains(indexPath.row) else { return cell }
        let team = teams[indexPath.row]
        let installed = Bundle.main.bundleIdentifier == "com.omega.store." + team.identifier
        var content = UIListContentConfiguration.subtitleCell()
        content.text = team.name
        content.textProperties.numberOfLines = 0
        content.secondaryText = installed ? team.type.localizedDescription + " • Used to install Omega Store" : team.type.localizedDescription
        content.secondaryTextProperties.numberOfLines = 0
        cell.contentConfiguration = content
        cell.accessoryType = .none
        cell.accessibilityTraits.insert(.button)
        return cell
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "Use the same team you used in Omega Loader to keep your apps and updates together."
    }
}
