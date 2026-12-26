//
//  AgentWork.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import Foundation

/// What the agent has done for a request. This includes every run that an
/// answer of the user continued.
struct AgentWork {
    struct Answer {
        var question: String
        var text: String
    }

    private static let maxDescribedActions = 40

    /// What the user asked for.
    var request: String
    /// What the model was told for it.
    var goal: String
    var actions: [String] = []
    var answers: [Answer] = []
    var lastText: String?
    /// `nil` while a run is in progress.
    var outcome: String?

    /// The goal of a run that continues this after the last answer.
    var continuedGoal: String {
        """
        \(goal)

        # Your work so far

        You have already worked on this, and the user has answered your question.

        \(details)

        Continue from the current screenshot. Never repeat actions that were \
        already sent. Check the screenshot for their effect. If the last answer \
        is to stop or declines what you asked for, do nothing more and call `done`.
        """
    }

    var details: String {
        var sections: [String] = []
        if !actions.isEmpty {
            let list = actions.suffix(Self.maxDescribedActions)
                .map { "- \($0)" }
                .joined(separator: "\n")
            sections.append("Actions already sent:\n\(list)")
        }
        if !answers.isEmpty {
            let list = answers
                .map { "- You asked: \($0.question)\n  The user answered: \($0.text)" }
                .joined(separator: "\n")
            sections.append("Questions:\n\(list)")
        }
        if let outcome {
            sections.append("Outcome: \(outcome)")
        }
        return sections.joined(separator: "\n\n")
    }
}
