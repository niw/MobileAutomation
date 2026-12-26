//
//  NotificationManager.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/19/26.
//

import Foundation
import UserNotifications

enum NotificationManager {
    private static let questionCategoryPrefix = "question-"
    private static let choiceActionPrefix = "choice-"
    private static let replyActionIdentifier = "reply"

    static func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else {
            return
        }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    static func notifyFinished(success: Bool, summary: String?, isSilent: Bool) async {
        let content = UNMutableNotificationContent()
        content.title = success ? "Agent finished" : "Agent could not complete"
        if let summary, !summary.isEmpty {
            content.body = summary
        } else {
            content.body = success ? "Goal achieved." : "Goal failed."
        }
        content.sound = isSilent ? nil : .default
        await send(content: content)
    }

    static func notifyStopped(isSilent: Bool) async {
        let content = UNMutableNotificationContent()
        content.title = "Agent stopped"
        content.body = "The agent loop ended without completing."
        content.sound = isSilent ? nil : .default
        await send(content: content)
    }

    static func notifyError(message: String, isSilent: Bool) async {
        let content = UNMutableNotificationContent()
        content.title = "Agent error"
        content.body = message
        content.sound = isSilent ? nil : .default
        await send(content: content)
    }

    static func notifyCallEnded(message: String) async {
        let content = UNMutableNotificationContent()
        content.title = "Voice call ended"
        content.body = message
        content.sound = .default
        await send(content: content)
    }

    // MARK: - Questions

    /// Shows `question` with a button for each choice and one to reply.
    ///
    /// NOTE: A banner shows only the first two actions, which are the choices.
    static func notifyQuestion(_ question: PendingQuestion, isSilent: Bool) async {
        // The choices could send or delete something, so nobody else may take
        // them on a locked device.
        var actions = question.choices.enumerated().map { index, choice in
            UNNotificationAction(
                identifier: "\(choiceActionPrefix)\(index)",
                title: choice,
                options: .authenticationRequired
            )
        }
        actions.append(
            UNTextInputNotificationAction(
                identifier: replyActionIdentifier,
                title: "Reply…",
                options: .authenticationRequired,
                textInputButtonTitle: "Send",
                textInputPlaceholder: "Answer"
            )
        )
        // The titles belong to the category, so each question needs its own.
        let category = UNNotificationCategory(
            identifier: "\(questionCategoryPrefix)\(question.id.uuidString)",
            actions: actions,
            intentIdentifiers: []
        )
        let center = UNUserNotificationCenter.current()
        center.setNotificationCategories([category])
        // Returns when the category is registered.
        _ = await center.notificationCategories()

        let content = UNMutableNotificationContent()
        content.title = "The agent has a question"
        content.body = question.text
        content.categoryIdentifier = category.identifier
        content.sound = isSilent ? nil : .default
        await send(content: content, identifier: question.id.uuidString)
    }

    static func notifyQuestionExpired() async {
        let content = UNMutableNotificationContent()
        content.title = "The agent no longer waits for this answer"
        content.body = "Open the app to start again."
        await send(content: content)
    }

    static func removeQuestion(_ question: PendingQuestion) {
        UNUserNotificationCenter.current()
            .removeDeliveredNotifications(withIdentifiers: [question.id.uuidString])
    }

    /// Removes the questions of a process that ended before the answer.
    static func removeAllQuestions() async {
        let center = UNUserNotificationCenter.current()
        let identifiers = await center.deliveredNotifications()
            .map(\.request)
            .filter { $0.content.categoryIdentifier.hasPrefix(questionCategoryPrefix) }
            .map(\.identifier)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    static func isQuestion(_ notification: UNNotification) -> Bool {
        notification.request.content.categoryIdentifier.hasPrefix(questionCategoryPrefix)
    }

    /// Returns `nil` if `response` does not answer a question.
    static func answer(
        of response: UNNotificationResponse
    ) -> (id: PendingQuestion.ID, answer: PendingQuestion.Answer)? {
        guard isQuestion(response.notification),
              let id = UUID(uuidString: response.notification.request.identifier)
        else {
            return nil
        }
        if let response = response as? UNTextInputNotificationResponse {
            return (id, .text(response.userText))
        }
        guard response.actionIdentifier.hasPrefix(choiceActionPrefix),
              let index = Int(response.actionIdentifier.dropFirst(choiceActionPrefix.count))
        else {
            return nil
        }
        return (id, .choice(index))
    }

    // MARK: -

    private static func send(content: UNNotificationContent, identifier: String = UUID().uuidString) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            break
        case .denied, .notDetermined:
            return
        @unknown default:
            return
        }
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }
}
