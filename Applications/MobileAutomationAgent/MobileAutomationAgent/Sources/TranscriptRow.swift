//
//  TranscriptRow.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/19/26.
//

import Foundation
import SwiftUI
import UIKit

struct TranscriptRow: View {
    var entry: TurnEntry
    var image: UIImage?

    var body: some View {
        switch entry.content {
        case .message(let text):
            row(label: "You", color: .blue, body: text)
        case .assistantText(let text):
            row(label: "Agent", color: .purple, body: text)
        case .toolUse(_, let name, let input):
            row(
                label: "tool",
                color: .indigo,
                body: "\(name)(\(input.compactDescription))"
            )
        case .toolResult(_, let name, let content, let isError):
            row(
                label: isError ? "tool ✗" : "tool →",
                color: isError ? .red : .green,
                body: "\(name): \(content)"
            )
        case .observation(let content, let isError, let hasImage):
            row(
                label: "Screen",
                color: isError ? .red : .teal,
                body: hasImage && image == nil ? "\(content) (screenshot not saved)" : content
            )
        case .question(let text, let choices):
            row(
                label: "Question",
                color: .orange,
                body: choices.isEmpty ? text : "\(text)\n\(choices.joined(separator: " / "))"
            )
        case .finished(let summary, let success, let stopReason):
            let label = success == true ? "Done" : (success == false ? "Failed" : "Stop")
            let color: Color = success == true ? .green : (success == false ? .red : .orange)
            let body = summary?.isEmpty == false ? summary! : "stop_reason: \(stopReason)"
            row(label: label, color: color, body: body)
        case .error(let message):
            row(label: "Error", color: .red, body: message)
        }
    }

    private func row(label: String, color: Color, body: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(color)
            Text(body)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(.separator, lineWidth: 1)
                    )
            }
        }
        .padding(.vertical, 2)
    }
}
