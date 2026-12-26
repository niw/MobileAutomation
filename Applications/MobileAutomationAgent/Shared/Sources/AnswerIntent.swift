//
//  AnswerIntent.swift
//  Shared
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import AppIntents
import Foundation

/// The app adds this to `AppDependencyManager`, because the widget extension
/// has no access to the agent.
struct QuestionControl: Sendable {
    /// Takes the ID of the question and the index of the choice.
    var answer: @MainActor @Sendable (UUID, Int) -> Void
}

/// Answers a question of the agent from the Live Activity. iOS runs this in the
/// app.
struct AnswerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Answer"
    static let isDiscoverable = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Question")
    var questionID: String

    @Parameter(title: "Choice")
    var choice: Int

    @Dependency
    private var questionControl: QuestionControl

    init() {
    }

    init(questionID: UUID, choice: Int) {
        self.questionID = questionID.uuidString
        self.choice = choice
    }

    /// NOTE: iOS may run this again. The app ignores an answer to a question
    /// that is no longer pending.
    @MainActor
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: questionID) {
            questionControl.answer(id, choice)
        }
        return .result()
    }
}
