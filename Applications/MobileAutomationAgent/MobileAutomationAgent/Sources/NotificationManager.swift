//
//  NotificationManager.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/19/26.
//

import Foundation
import UserNotifications

enum NotificationManager {
    private static let requestCategoryPrefix = "question-"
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

    // MARK: - Requests

    /// Shows `request` with a button for each choice and one to reply.
    ///
    /// NOTE: A banner shows only the first two actions, which are the choices.
    static func notifyRequest(_ request: UserRequest, isSilent: Bool) async {
        // The choices could send or delete something, so nobody else may take
        // them on a locked device.
        var actions = request.choices.enumerated().map { index, choice in
            UNNotificationAction(
                identifier: "\(choiceActionPrefix)\(index)",
                title: choice,
                options: .authenticationRequired
            )
        }
        // A setup is only possible in the app.
        if request.setupItems == nil {
            actions.append(
                UNTextInputNotificationAction(
                    identifier: replyActionIdentifier,
                    title: "Reply…",
                    options: .authenticationRequired,
                    textInputButtonTitle: "Send",
                    textInputPlaceholder: "Answer"
                )
            )
        }
        // The titles belong to the category, so each request needs its own.
        let category = UNNotificationCategory(
            identifier: "\(requestCategoryPrefix)\(request.id.uuidString)",
            actions: actions,
            intentIdentifiers: []
        )
        let center = UNUserNotificationCenter.current()
        center.setNotificationCategories([category])
        // Returns when the category is registered.
        _ = await center.notificationCategories()

        let content = UNMutableNotificationContent()
        content.title = request.setupItems == nil ? "The agent has a question" : "The agent needs your help"
        content.body = request.text
        content.categoryIdentifier = category.identifier
        content.sound = isSilent ? nil : .default
        await send(content: content, identifier: request.id.uuidString)
    }

    static func notifyRequestExpired() async {
        let content = UNMutableNotificationContent()
        content.title = "The agent no longer waits for this answer"
        content.body = "Open the app to start again."
        await send(content: content)
    }

    static func removeRequest(_ request: UserRequest) {
        UNUserNotificationCenter.current()
            .removeDeliveredNotifications(withIdentifiers: [request.id.uuidString])
    }

    /// Removes the requests of a process that ended before the response.
    static func removeAllRequests() async {
        let center = UNUserNotificationCenter.current()
        let identifiers = await center.deliveredNotifications()
            .map(\.request)
            .filter { $0.content.categoryIdentifier.hasPrefix(requestCategoryPrefix) }
            .map(\.identifier)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    private static func isRequest(_ notification: UNNotification) -> Bool {
        notification.request.content.categoryIdentifier.hasPrefix(requestCategoryPrefix)
    }

    /// Returns `nil` if `response` does not respond to a request.
    static func userResponse(
        of response: UNNotificationResponse
    ) -> (id: UserRequest.ID, response: UserResponse)? {
        guard isRequest(response.notification),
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
