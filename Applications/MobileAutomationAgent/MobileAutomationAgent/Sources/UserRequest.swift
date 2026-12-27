//
//  UserRequest.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import AgentSupport
import Foundation

/// Something that the agent needs from the user before it goes on.
///
/// NOTE: The agent controls this device, so it could respond to its own request.
/// No run is active while a request is pending, and only the response to the
/// pending one, which `id` identifies, starts another run.
struct UserRequest: Identifiable, Equatable {
    enum Kind: Equatable {
        case question
        case stepLimit
    }

    var id: UUID = .init()
    var kind: Kind
    var text: String
    var choices: [String]

    init(_ question: AgentQuestion) {
        kind = .question
        text = question.text
        choices = question.choices
    }

    init(stepLimit: Int) {
        kind = .stepLimit
        text = "The agent is not done after \(stepLimit) steps. Continue?"
        choices = ["Continue", "Stop"]
    }

    /// The button of the board selects one of two choices, like the buttons in
    /// the Live Activity.
    var isAnswerableOnBoard: Bool {
        choices.count == 2
    }

    /// Returns `nil` if `response` has no text or is not one of the choices.
    func text(of response: UserResponse) -> String? {
        switch response {
        case .choice(let index):
            return choices.indices.contains(index) ? choices[index] : nil
        case .text(let text):
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        case .dismissed:
            return nil
        }
    }

    /// Whether `response` ends the work without asking the model.
    func isStop(_ response: UserResponse) -> Bool {
        response == .dismissed || (kind == .stepLimit && response == .choice(1))
    }
}

enum UserResponse: Equatable {
    /// An index of `UserRequest.choices`.
    case choice(Int)
    case text(String)
    /// The user does not want to go on.
    case dismissed
}
