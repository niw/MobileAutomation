//
//  PictureInPictureTranscriptView.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

/// The picture in the floating window.
///
/// NOTE: This is rendered as an image, so it has no animation, and nothing that
/// needs UIKit, such as `ProgressView`.
struct PictureInPictureTranscriptView: View {
    static let size = CGSize(width: 480, height: 320)
    /// Keeps the content out of the round corners, which iOS cuts off. Their
    /// radius is about 80 in the smallest window.
    static let inset: CGFloat = 34

    var content: PictureInPictureContent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            status
                .font(.system(size: 28, weight: .bold))
                .lineLimit(1)
            ForEach(Array(content.lines.enumerated()), id: \.offset) { index, line in
                row(for: line)
                    .foregroundStyle(index == content.lines.count - 1 ? .primary : .secondary)
            }
        }
        .padding(Self.inset)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(.black)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var status: some View {
        switch content.status {
        case .running(let activity):
            status(activity, systemImage: "sparkles", color: .blue)
        case .waiting:
            status("Waiting for You", systemImage: "questionmark.circle.fill", color: .orange)
        case .succeeded:
            status("Done", systemImage: "checkmark.circle.fill", color: .green)
        case .unsuccessful:
            status("Not Done", systemImage: "exclamationmark.circle.fill", color: .orange)
        case .failed:
            status("Failed", systemImage: "xmark.octagon.fill", color: .red)
        case .stopped:
            status("Stopped", systemImage: "stop.circle.fill", color: .gray)
        case .inCall:
            status("In Call", systemImage: "phone.fill", color: .green)
        }
    }

    private func status(_ text: String, systemImage: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(color)
            Text(text)
        }
    }

    private func row(for line: PictureInPictureContent.Line) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            icon(for: line.kind)
                .font(.system(size: 19))
                .frame(width: 26)
            Text(line.count > 1 ? "\(line.text) ×\(line.count)" : line.text)
                .font(.system(size: 23))
                .lineLimit(2)
        }
    }

    private func icon(for kind: PictureInPictureContent.Line.Kind) -> some View {
        switch kind {
        case .request:
            Image(systemName: "person.fill")
                .foregroundStyle(.blue)
        case .text:
            Image(systemName: "text.bubble")
                .foregroundStyle(.purple)
        case .action:
            Image(systemName: "cursorarrow.click")
                .foregroundStyle(.teal)
        case .question:
            Image(systemName: "questionmark")
                .foregroundStyle(.orange)
        case .error:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        }
    }
}

#Preview("Running") {
    PictureInPictureTranscriptView(content: PictureInPictureContent(turn: ChatTurn(
        request: "Turn off Wi-Fi",
        entries: [
            TurnEntry(content: .message("Turn off Wi-Fi")),
            TurnEntry(content: .assistantText("Opening Settings.")),
            TurnEntry(content: .toolUse(id: "1", name: "open_app", input: .object(["name": .string("Settings")]))),
            TurnEntry(content: .toolUse(id: "2", name: "mouse_click", input: .object([:]))),
            TurnEntry(content: .toolUse(id: "3", name: "mouse_click", input: .object([:]))),
        ]
    )))
}

#Preview("Question") {
    PictureInPictureTranscriptView(content: PictureInPictureContent(turn: ChatTurn(
        request: "",
        state: .waiting,
        entries: [
            TurnEntry(content: .message("明日の夜7時に会えるか、田中さんにメッセージで聞いて")),
            TurnEntry(content: .assistantText("メッセージを開いて、田中さんとの会話を探します。見つからない場合は連絡先から新しい会話を作成します。")),
            TurnEntry(content: .toolUse(id: "1", name: "keyboard_type_text", input: .object([:]))),
            TurnEntry(content: .question(text: "田中さんに「明日の夜7時に会えますか？」と送りますか？", choices: [])),
        ]
    )))
}

#Preview("Failed") {
    PictureInPictureTranscriptView(content: PictureInPictureContent(turn: ChatTurn(
        request: "",
        state: .failed,
        entries: [
            TurnEntry(content: .message("Turn off Wi-Fi")),
            TurnEntry(content: .error("LLM call failed: The Internet connection appears to be offline.")),
        ]
    )))
}

#Preview("In Call") {
    PictureInPictureTranscriptView(content: PictureInPictureContent(turn: nil))
}
