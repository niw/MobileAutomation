//
//  QuestionRow.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import Foundation
import SwiftUI

/// A question of the agent, with the choices and a text field to answer it.
struct QuestionRow: View {
    @Environment(AnyAgentService.self)
    private var service

    @Environment(UserRequestCenter.self)
    private var requests

    @State
    private var reply: String = ""

    var question: UserRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "questionmark.circle.fill")
                    .foregroundStyle(.orange)
                Text(question.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    requests.respond(.dismissed, to: question.id)
                } label: {
                    Label("Dismiss", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        .padding(12)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(-12)
            }
            if !question.choices.isEmpty {
                choices
            }
            if question.isAnswerableOnBoard, service.isConnected {
                Text("On the board, hold the button for “\(question.choices[0])” or press it for “\(question.choices[1])”.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                TextField("Answer", text: $reply, axis: .vertical)
                    .lineLimit(1 ... 4)
                Button {
                    requests.respond(.text(reply), to: question.id)
                } label: {
                    Label("Send", systemImage: "arrow.up.circle.fill")
                        .labelStyle(.iconOnly)
                        .font(.title2)
                }
                .buttonStyle(.borderless)
                .disabled(question.text(of: .text(reply)) == nil)
            }
        }
        // Not the answer to another question.
        .onChange(of: question.id) {
            reply = ""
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
        ForEach(Array(question.choices.enumerated()), id: \.offset) { index, choice in
            Button {
                requests.respond(.choice(index), to: question.id)
            } label: {
                Text(choice)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

#Preview {
    List {
        QuestionRow(
            question: UserRequest(
                .init(text: "Send “See you at 7” to Alex?", choices: ["Send", "Don't Send"])
            )
        )
        QuestionRow(question: UserRequest(.init(text: "Which Alex do you mean?")))
        QuestionRow(question: UserRequest(stepLimit: 30))
    }
    .previewEnvironment()
}
