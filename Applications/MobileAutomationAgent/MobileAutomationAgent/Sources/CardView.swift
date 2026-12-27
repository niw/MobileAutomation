//
//  CardView.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

/// Something in the chat that needs the user, and goes away afterwards.
struct CardView<Content: View>: View {
    var title: Text
    var systemImage: String
    var onClose: () -> Void

    @ViewBuilder
    var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: systemImage)
                    .foregroundStyle(.orange)
                title
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onClose) {
                    Label("Close", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        // A larger area to tap, without a higher title.
                        .padding(12)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(-12)
            }
            content
        }
        .padding(16)
        .background(.background.secondary, in: .rect(cornerRadius: 24))
    }
}

#Preview {
    CardView(title: Text("Set Up"), systemImage: "wrench.and.screwdriver.fill") {
    } content: {
        Text("Content")
    }
    .padding()
}
