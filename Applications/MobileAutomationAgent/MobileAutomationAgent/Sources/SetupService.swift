//
//  SetupService.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import Observation

/// Knows what is ready, and which items the card in the chat shows.
@MainActor
@Observable
final class SetupService {
    enum PointerStatus {
        case untested
        case testing
        case working
        case notWorking
    }

    struct Card {
        var items: [SetupItem]
        /// Whether the card goes away as soon as all items are ready.
        var closesAutomatically: Bool
    }

    private(set) var card: Card?
    private(set) var pointerStatus: PointerStatus = .untested

    let pointerTarget = PointerTarget()

    @ObservationIgnored
    private let agentService: AnyAgentService

    @ObservationIgnored
    private let screenCapture: AnyScreenCaptureService

    @ObservationIgnored
    private var testTask: Task<Void, Never>?

    @ObservationIgnored
    private var observationTask: Task<Void, Never>?

    init(
        agentService: AnyAgentService,
        screenCapture: AnyScreenCaptureService,
        card: Card? = nil,
        pointerStatus: PointerStatus = .untested
    ) {
        self.agentService = agentService
        self.screenCapture = screenCapture
        self.card = card
        self.pointerStatus = pointerStatus
    }

    func isReady(_ item: SetupItem) -> Bool {
        switch item {
        case .apiKey:
            agentService.missingKeyProvider == nil
        case .controller:
            agentService.isConnected
        case .screenCapture:
            screenCapture.state == .capturing
        case .assistiveTouch:
            pointerStatus == .working
        }
    }

    // MARK: - Card

    /// Shows what is missing, if anything, and follows the state of the items.
    func start() {
        guard observationTask == nil else {
            return
        }
        // NOTE: The state of AssistiveTouch is unknown until the user tests it.
        // Asking for that at every launch would be annoying.
        let missingItems = SetupItem.allCases.filter { item in
            !isReady(item) && !(item == .assistiveTouch && Configuration.hasPointerWorked)
        }
        if !missingItems.isEmpty {
            card = Card(items: missingItems, closesAutomatically: true)
        }
        let readyItems = Observations { [weak self] in
            SetupItem.allCases.filter { self?.isReady($0) == true }
        }
        observationTask = Task { [weak self] in
            var isConnected: Bool?
            for await items in readyItems {
                guard let self else {
                    return
                }
                if let isConnected, isConnected != items.contains(.controller) {
                    // The test was about another controller.
                    resetPointerTest()
                }
                isConnected = items.contains(.controller)
                update()
            }
        }
    }

    func showAllItems() {
        card = Card(items: SetupItem.allCases, closesAutomatically: false)
    }

    func closeCard() {
        card = nil
    }

    private func update() {
        if let card, card.closesAutomatically, card.items.allSatisfy(isReady) {
            self.card = nil
        }
    }

    // MARK: - Pointer

    /// Clicks `pointerTarget`, which has to be visible.
    func testPointer() {
        pointerStatus = .testing
        testTask = Task {
            do {
                let isWorking = try await pointerTarget.receivesClick(agentService.click(at:))
                try Task.checkCancellation()
                if isWorking {
                    Configuration.hasPointerWorked = true
                }
                pointerStatus = isWorking ? .working : .notWorking
            } catch {
                guard !Task.isCancelled else {
                    return
                }
                pointerStatus = .untested
                agentService.lastError = error.localizedDescription
            }
        }
    }

    /// Call this when the user may have changed the settings of AssistiveTouch.
    func resetPointerTest() {
        testTask?.cancel()
        testTask = nil
        pointerStatus = .untested
    }
}
