//
//  PreviewAgentService.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import Observation

@MainActor
@Observable
final class PreviewAgentService: AgentServiceProtocol {
    var connectionState: ConnectionState
    var isRunning: Bool
    var missingKeyProvider: AgentProvider?
    var lastError: String?

    init(
        connectionState: ConnectionState = .disconnected,
        isRunning: Bool = false,
        missingKeyProvider: AgentProvider? = nil,
        lastError: String? = nil
    ) {
        self.connectionState = connectionState
        self.isRunning = isRunning
        self.missingKeyProvider = missingKeyProvider
        self.lastError = lastError
    }

    func updateAvailability() {
    }

    func connect() {
    }

    func disconnect() {
    }

    func prepareRun() {
    }

    func send(_ text: String) -> Bool {
        true
    }

    func stopRun() {
    }

    func delete(_ item: ChatItem) {
    }

    func deleteChat() {
    }

    func click(at position: CGPoint) async throws {
    }
}
