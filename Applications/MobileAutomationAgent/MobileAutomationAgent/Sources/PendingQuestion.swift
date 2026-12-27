//
//  PendingQuestion.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import AgentSupport
import Foundation

/// A question that has no answer yet.
///
/// NOTE: The agent controls this device, so it could answer its own question.
/// No run is active while a question is pending, and only the answer to the
/// pending one, which `id` identifies, starts another run.
struct PendingQuestion: Identifiable, Equatable {
    enum Reason {
        case agent
        case stepLimit
    }

    enum Answer: Equatable {
        /// An index of `choices`.
        case choice(Int)
        case text(String)
    }

    var id: UUID = .init()
    var reason: Reason
    var text: String
    var choices: [String]

    /// The button of the board selects one of two choices, like the buttons in
    /// the Live Activity.
    var isAnswerableOnBoard: Bool {
        choices.count == 2
    }

    init(_ question: AgentQuestion) {
        reason = .agent
        text = question.text
        choices = question.choices
    }

    init(stepLimit: Int) {
        reason = .stepLimit
        text = "The agent is not done after \(stepLimit) steps. Continue?"
        choices = ["Continue", "Stop"]
    }

    /// Returns `nil` if `answer` is empty or not one of the choices.
    func text(of answer: Answer) -> String? {
        switch answer {
        case .choice(let index):
            return choices.indices.contains(index) ? choices[index] : nil
        case .text(let text):
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
    }

    /// Whether `answer` ends the work without asking the model.
    func isStop(_ answer: Answer) -> Bool {
        reason == .stepLimit && answer == .choice(1)
    }
}
