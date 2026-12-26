//
//  AgentQuestion.swift
//  AgentSupport
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import Foundation

/// Predefined tool name used to ask the user something. Like
/// `agentDoneToolName`, it ends the loop. The answer has to be a part of the
/// goal of another run.
public let agentAskToolName = "ask"

/// What the model wants to know from the user before it goes on.
public struct AgentQuestion: Sendable, Hashable {
    public static let maxChoices = 2

    static let invalidMessage = """
    Not asked, because `question` is empty or there are more than \(maxChoices) `choices`.
    """

    public var text: String
    /// Short answers to choose from. Empty for an open question.
    public var choices: [String]

    public init(text: String, choices: [String] = []) {
        self.text = text
        self.choices = choices
    }

    /// Returns `nil` if the model did not call the tool as described.
    init?(input: JSONValue) {
        guard let text = input["question"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else {
            return nil
        }
        let choices = (input["choices"]?.arrayValue ?? [])
            .compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard choices.count <= Self.maxChoices else {
            return nil
        }
        self.init(text: text, choices: choices)
    }
}
