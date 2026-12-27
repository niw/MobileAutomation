//
//  PictureInPictureTranscriptView.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

/// The last steps of the agent.
struct PictureInPictureTranscriptView: View {
    var content: PictureInPictureContent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: content.status.systemImage)
                    .foregroundStyle(content.status.color)
                Text(content.status.title)
            }
            .font(.system(size: 28, weight: .bold))
            .lineLimit(1)
            ForEach(Array(content.lines.enumerated()), id: \.offset) { index, line in
                row(for: line)
                    .foregroundStyle(index == content.lines.count - 1 ? .primary : .secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

#Preview("Running", traits: .fixedLayout(width: 480, height: 320)) {
    PictureInPictureFrameView(frame: PictureInPictureFrame(
        content: PictureInPictureContent(turn: ChatTurn(
            request: "",
            entries: [
                TurnEntry(content: .message("Turn off Wi-Fi")),
                TurnEntry(content: .assistantText("Opening Settings.")),
                TurnEntry(content: .toolUse(id: "1", name: "mouse_click", input: .object([:]))),
                TurnEntry(content: .toolUse(id: "2", name: "mouse_click", input: .object([:]))),
            ]
        )),
        style: .lastSteps
    ))
    .clipShape(.rect(cornerRadius: 80))
}

#Preview("Question", traits: .fixedLayout(width: 480, height: 320)) {
    PictureInPictureFrameView(frame: PictureInPictureFrame(
        content: PictureInPictureContent(turn: ChatTurn(
            request: "",
            state: .waiting,
            entries: [
                TurnEntry(content: .message("明日の夜7時に会えるか、田中さんにメッセージで聞いて")),
                TurnEntry(content: .assistantText("メッセージを開いて、田中さんとの会話を探します。見つからない場合は連絡先から新しい会話を作成します。")),
                TurnEntry(content: .question(text: "田中さんに「明日の夜7時に会えますか？」と送りますか？", choices: [])),
            ]
        )),
        style: .lastSteps
    ))
    .clipShape(.rect(cornerRadius: 80))
}

#Preview("Failed", traits: .fixedLayout(width: 480, height: 320)) {
    PictureInPictureFrameView(frame: PictureInPictureFrame(
        content: PictureInPictureContent(turn: ChatTurn(
            request: "",
            state: .failed,
            entries: [
                TurnEntry(content: .message("Turn off Wi-Fi")),
                TurnEntry(content: .error("LLM call failed: The Internet connection appears to be offline.")),
            ]
        )),
        style: .lastSteps
    ))
    .clipShape(.rect(cornerRadius: 80))
}
