//
//  SplashView.swift
//  SideStore
//
//  Created by Magesh K on 14/8/26.
//  Copyright © 2026 SideStore. All rights reserved.
//

import SwiftUI

@MainActor
final class SplashViewModel: ObservableObject {
    @Published var status: String = ""

    func updateStatus(_ text: String) {
        status = text
    }
}

struct SplashView: View {
    @ObservedObject var viewModel: SplashViewModel

    var body: some View {
        ZStack {
            #if !os(tvOS)
                Color(.systemBackground)
                    .ignoresSafeArea()
            #else
                Color.black
                    .ignoresSafeArea()
            #endif

            VStack(spacing: 16) {
                Spacer()

                Image(uiImage: UIImage(named: "OmegaBadge") ?? UIImage(named: "AppIcon60x60") ?? UIImage(systemName: "app.fill")!)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 104, height: 104)
                    .cornerRadius(24)
                    .shadow(color: Color.black.opacity(0.15), radius: 10, x: 0, y: 5)

                Text(Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "Omega Store")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.primary)

                Spacer()

                if !viewModel.status.isEmpty {
                    Text(viewModel.status)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .transition(.opacity)
                }
            }
            .padding(.bottom, 48)
        }
    }
}
