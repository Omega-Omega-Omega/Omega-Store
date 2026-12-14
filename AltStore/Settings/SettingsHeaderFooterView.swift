//
//  SettingsHeaderFooterView.swift
//  AltStore
//
//  Created by Riley Testut on 8/31/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

@preconcurrency import UIKit


final class SettingsHeaderFooterView: UITableViewHeaderFooterView
{
    @IBOutlet var primaryLabel: UILabel!
    @IBOutlet var secondaryLabel: UILabel!
    @IBOutlet var button: UIButton!
        
    @IBOutlet private var stackView: UIStackView!
    
    override func awakeFromNib()
    {
        super.awakeFromNib()
        
        self.primaryLabel.font = .preferredFont(forTextStyle: .subheadline)
        self.primaryLabel.textColor = .secondaryLabel
        self.primaryLabel.adjustsFontForContentSizeCategory = true
        self.primaryLabel.numberOfLines = 0
        self.primaryLabel.accessibilityTraits.insert(.header)
        self.secondaryLabel.font = .preferredFont(forTextStyle: .footnote)
        self.secondaryLabel.adjustsFontForContentSizeCategory = true
        self.secondaryLabel.textColor = .secondaryLabel
        self.secondaryLabel.numberOfLines = 0
        self.button.tintColor = .systemRed
        self.button.setTitleColor(.systemRed, for: .normal)
        self.button.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        self.button.titleLabel?.adjustsFontForContentSizeCategory = true
        self.contentView.layoutMargins = .zero
        self.contentView.preservesSuperviewLayoutMargins = true
        
        self.stackView.translatesAutoresizingMaskIntoConstraints = false
        self.contentView.addSubview(self.stackView)
        
        NSLayoutConstraint.activate([self.stackView.leadingAnchor.constraint(equalTo: self.contentView.layoutMarginsGuide.leadingAnchor),
                                     self.stackView.trailingAnchor.constraint(equalTo: self.contentView.layoutMarginsGuide.trailingAnchor),
                                     self.stackView.topAnchor.constraint(equalTo: self.contentView.layoutMarginsGuide.topAnchor),
                                     self.stackView.bottomAnchor.constraint(equalTo: self.contentView.layoutMarginsGuide.bottomAnchor)])
    }
}
