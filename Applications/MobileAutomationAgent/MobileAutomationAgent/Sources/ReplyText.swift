//
//  ReplyText.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

/// A message of the agent.
struct ReplyText: View {
    var text: String
    var isSpoken: Bool = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if isSpoken {
                Image(systemName: "waveform")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Spoken")
            }
            Text(formattedText)
        }
        .padding(.trailing, 24)
    }

    private var formattedText: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

#Preview {
    VStack(alignment: .leading) {
        ReplyText(text: "Wi-Fi is **off**.")
        ReplyText(text: "OK, one moment.", isSpoken: true)
    }
    .padding()
}
