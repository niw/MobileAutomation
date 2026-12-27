//
//  NotificationRequestPresenter.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation

@MainActor
final class NotificationRequestPresenter: UserRequestPresenter {
    /// Set while requests are spoken.
    var isSilent: Bool = false

    /// Keeps the notification of a request and its removal in order.
    private var task: Task<Void, Never>?

    func present(_ request: UserRequest) {
        let previousTask = task
        task = Task { [isSilent] in
            await previousTask?.value
            await NotificationManager.notifyRequest(request, isSilent: isSilent)
        }
    }

    func withdraw(_ request: UserRequest) {
        let previousTask = task
        task = Task {
            await previousTask?.value
            NotificationManager.removeRequest(request)
        }
    }
}
