//
//  BoardRequestPresenter.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import MobileAutomationSupport

/// Lets the user choose one of two choices with the button of the board, whose
/// LED blinks meanwhile.
@MainActor
final class BoardRequestPresenter: UserRequestPresenter {
    private struct Confirmation {
        var number: Int
        var requestID: UserRequest.ID
    }

    private let center: UserRequestCenter

    private var confirmation: Confirmation?

    /// The last number that was used, so that a late answer matches no other
    /// request.
    private var lastNumber: Int = 0

    private var answerTask: Task<Void, Never>?

    /// The connected board, if any.
    var client: Client? {
        didSet {
            clientDidChange()
        }
    }

    init(center: UserRequestCenter) {
        self.center = center
    }

    func present(_ request: UserRequest) {
        guard request.isAnswerableOnBoard, let client else {
            return
        }
        let numbers = Client.confirmationNumbers
        lastNumber = lastNumber < numbers.upperBound ? lastNumber + 1 : numbers.lowerBound
        do {
            try client.requestConfirmation(number: lastNumber)
            confirmation = Confirmation(number: lastNumber, requestID: request.id)
        } catch {
            // The user can still respond everywhere else.
            confirmation = nil
        }
    }

    func withdraw(_ request: UserRequest) {
        guard confirmation?.requestID == request.id else {
            return
        }
        confirmation = nil
        try? client?.cancelConfirmation()
    }

    private func clientDidChange() {
        answerTask?.cancel()
        answerTask = nil
        confirmation = nil
        guard let client else {
            return
        }
        // The app may have ended during a request.
        try? client.cancelConfirmation()
        let answers = client.confirmationAnswers
        answerTask = Task { [weak self] in
            for await answer in answers {
                self?.handle(answer)
            }
        }
        if let request = center.pending {
            present(request)
        }
    }

    private func handle(_ answer: ConfirmationAnswer) {
        guard let confirmation, confirmation.number == answer.number else {
            return
        }
        // The board waits for one answer only.
        self.confirmation = nil
        center.respond(.choice(answer.isAllowed ? 0 : 1), to: confirmation.requestID)
        if let request = center.pending, request.id == confirmation.requestID {
            present(request)
        }
    }
}
