//
//  MessageBubble.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

/// A message of the user.
struct MessageBubble: View {
    var text: String
    var isSpoken: Bool = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if isSpoken {
                Image(systemName: "waveform")
                    .font(.caption)
                    .accessibilityLabel("Spoken")
            }
            Text(text)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .foregroundStyle(.white)
        .background(.tint, in: .rect(cornerRadius: 20))
        .padding(.leading, 48)
    }
}

#Preview {
    VStack(alignment: .trailing) {
        MessageBubble(text: "Turn off Wi-Fi")
        MessageBubble(text: "Open Settings and turn on Bluetooth, and then go back to the Home Screen.", isSpoken: true)
    }
    .padding()
}
