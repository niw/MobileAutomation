//
//  QuestionCard.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import Foundation
import SwiftUI

/// A question of the agent with its choices. The composer takes any other
/// answer.
struct QuestionCard: View {
    var request: UserRequest

    @Environment(AnyAgentService.self)
    private var service

    @Environment(UserRequestCenter.self)
    private var requests

    var body: some View {
        CardView(title: Text(request.text), systemImage: "questionmark.circle.fill") {
            requests.respond(.dismissed, to: request.id)
        } content: {
            if !request.choices.isEmpty {
                choices
            }
            if request.isAnswerableOnBoard, service.isConnected {
                Text("On the board, hold the button for “\(request.choices[0])” or press it for “\(request.choices[1])”.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var choices: some View {
        // Long choices do not fit next to each other.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                choiceButtons
            }
            VStack(spacing: 8) {
                choiceButtons
            }
        }
        .buttonStyle(.bordered)
    }

    private var choiceButtons: some View {
        ForEach(Array(request.choices.enumerated()), id: \.offset) { index, choice in
            Button {
                requests.respond(.choice(index), to: request.id)
            } label: {
                Text(choice)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

#Preview {
    VStack {
        QuestionCard(
            request: UserRequest(
                .init(text: "Send “See you at 7” to Alex?", choices: ["Send", "Don't Send"])
            )
        )
        QuestionCard(request: UserRequest(.init(text: "Which Alex do you mean?")))
        QuestionCard(request: UserRequest(stepLimit: 30))
    }
    .padding()
    .previewEnvironment()
}
