//
//  PictureInPictureCurrentStepView.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

/// What the agent does now, large enough for a small window.
struct PictureInPictureCurrentStepView: View {
    var content: PictureInPictureContent

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: content.status.systemImage)
                .font(.system(size: 72, weight: .semibold))
                .foregroundStyle(content.status.color)
                .frame(height: 84)
            Text(content.status.title)
                .font(.system(size: 46, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let message = content.message {
                Text(message.text)
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview("Running", traits: .fixedLayout(width: 480, height: 320)) {
    PictureInPictureFrameView(frame: PictureInPictureFrame(
        content: PictureInPictureContent(turn: ChatTurn(
            request: "",
            entries: [
                TurnEntry(content: .message("Wi-Fiをオフにして")),
                TurnEntry(content: .assistantText("設定を開いて、Wi-Fiの画面に進みます。")),
                TurnEntry(content: .toolUse(id: "1", name: "mouse_click", input: .object([:]))),
            ]
        )),
        style: .currentStep
    ))
    .clipShape(.rect(cornerRadius: 80))
}

#Preview("Question", traits: .fixedLayout(width: 480, height: 320)) {
    PictureInPictureFrameView(frame: PictureInPictureFrame(
        content: PictureInPictureContent(turn: ChatTurn(
            request: "",
            state: .waiting,
            entries: [
                TurnEntry(content: .question(text: "田中さんに「明日の夜7時に会えますか？」と送りますか？", choices: [])),
            ]
        )),
        style: .currentStep
    ))
    .clipShape(.rect(cornerRadius: 80))
}

#Preview("In Call", traits: .fixedLayout(width: 480, height: 320)) {
    PictureInPictureFrameView(frame: PictureInPictureFrame(
        content: PictureInPictureContent(turn: nil),
        style: .currentStep
    ))
    .clipShape(.rect(cornerRadius: 80))
}
