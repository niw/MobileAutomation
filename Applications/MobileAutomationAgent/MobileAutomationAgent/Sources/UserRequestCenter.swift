//
//  UserRequestCenter.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import Observation

/// A place outside the main screen where the user sees a request, and may be
/// able to respond to it.
@MainActor
protocol UserRequestPresenter: AnyObject {
    /// Does nothing if this place can't show `request`.
    func present(_ request: UserRequest)
    func withdraw(_ request: UserRequest)
}

/// Holds the one request that is pending, and shows it everywhere. The first
/// response counts, and removes it from the other places.
@MainActor
@Observable
final class UserRequestCenter {
    private(set) var pending: UserRequest?

    /// Acts on a valid response. The request stays pending until this withdraws
    /// it, so that the user can try again after a failure.
    @ObservationIgnored
    var onResponse: ((UserRequest, UserResponse) -> Void)?

    @ObservationIgnored
    private var presenters: [any UserRequestPresenter] = []

    func add(_ presenter: any UserRequestPresenter) {
        presenters.append(presenter)
    }

    func present(_ request: UserRequest) {
        withdraw()
        pending = request
        for presenter in presenters {
            presenter.present(request)
        }
    }

    func withdraw() {
        guard let request = pending else {
            return
        }
        pending = nil
        for presenter in presenters {
            presenter.withdraw(request)
        }
    }

    /// Returns `false` without doing anything unless the request is pending and
    /// the response fits to it.
    @discardableResult
    func respond(_ response: UserResponse, to id: UserRequest.ID) -> Bool {
        guard let request = pending,
              request.id == id,
              request.isStop(response) || request.text(of: response) != nil
        else {
            return false
        }
        onResponse?(request, response)
        return true
    }
}
