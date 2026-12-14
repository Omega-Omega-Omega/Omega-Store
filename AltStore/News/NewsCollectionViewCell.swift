//
//  NewsCollectionViewCell.swift
//  AltStore
//
//  Created by Riley Testut on 8/29/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

@preconcurrency import UIKit

final class NewsCollectionViewCell: UICollectionViewCell
{
    @IBOutlet var titleLabel: UILabel!
    @IBOutlet var captionLabel: UILabel!
    @IBOutlet var imageView: UIImageView!
    @IBOutlet var contentBackgroundView: UIView!
    
    override func awakeFromNib()
    {
        super.awakeFromNib()
        
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .title2).bolded()
        self.titleLabel.font = UIFont(descriptor: descriptor, size: 0.0)
        
        self.contentView.preservesSuperviewLayoutMargins = true
        
        self.titleLabel.adjustsFontForContentSizeCategory = true
        self.titleLabel.textColor = .label
        self.titleLabel.numberOfLines = 0
        self.captionLabel.font = .preferredFont(forTextStyle: .body)
        self.captionLabel.adjustsFontForContentSizeCategory = true
        self.captionLabel.textColor = .secondaryLabel
        self.captionLabel.numberOfLines = 0
        self.contentBackgroundView.layer.cornerRadius = 20
        self.contentBackgroundView.layer.cornerCurve = .continuous
        self.contentBackgroundView.clipsToBounds = true
        
        self.imageView.layer.cornerRadius = 16
        self.imageView.layer.cornerCurve = .continuous
        self.imageView.clipsToBounds = true
    }
}
