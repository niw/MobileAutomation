//
//  AgentServiceProtocol.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import Observation

enum ConnectionState {
    case disconnected
    case connected(deviceName: String)
    case failed(message: String)
}

@MainActor
protocol AgentServiceProtocol: AnyObject, Observable {
    var connectionState: ConnectionState { get }
    var isRunning: Bool { get }
    /// The selected provider, if it needs an API key that is not stored.
    var missingKeyProvider: AgentProvider? { get }
    var lastError: String? { get set }

    /// Call this when the settings may have changed.
    func updateAvailability()
    func connect()
    func disconnect()
    /// Shortens the start of a run that is likely to follow soon.
    func prepareRun()
    /// Returns whether `text` was sent. While a request is pending, it is the
    /// response.
    func send(_ text: String) -> Bool
    /// Also withdraws a pending request.
    func stopRun()
    /// Deletes one message with its turn.
    func delete(_ item: ChatItem)
    func deleteChat()
    /// Clicks while no run is in progress. `position` is from 0 to 1 on each
    /// axis of the screen.
    func click(at position: CGPoint) async throws
}

extension AgentServiceProtocol {
    var isConnected: Bool {
        if case .connected = connectionState {
            return true
        }
        return false
    }
}

@MainActor
@Observable
final class AnyAgentService: AgentServiceProtocol {
    private let service: any AgentServiceProtocol

    init(_ service: some AgentServiceProtocol) {
        self.service = service
    }

    var connectionState: ConnectionState {
        service.connectionState
    }

    var isRunning: Bool {
        service.isRunning
    }

    var lastError: String? {
        get {
            service.lastError
        }
        set {
            service.lastError = newValue
        }
    }

    var missingKeyProvider: AgentProvider? {
        service.missingKeyProvider
    }

    func updateAvailability() {
        service.updateAvailability()
    }

    func connect() {
        service.connect()
    }

    func disconnect() {
        service.disconnect()
    }

    func prepareRun() {
        service.prepareRun()
    }

    func send(_ text: String) -> Bool {
        service.send(text)
    }

    func stopRun() {
        service.stopRun()
    }

    func delete(_ item: ChatItem) {
        service.delete(item)
    }

    func deleteChat() {
        service.deleteChat()
    }

    func click(at position: CGPoint) async throws {
        try await service.click(at: position)
    }
}

extension AgentServiceProtocol {
    func eraseToAnyAgentService() -> AnyAgentService {
        AnyAgentService(self)
    }
}
