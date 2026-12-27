//
//  AgentInbox.swift
//  AgentSupport
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import Synchronization

/// Something that the user says during a run.
public struct AgentUserMessage: Sendable, Hashable, Identifiable {
    public var id: UUID
    public var text: String

    public init(id: UUID = UUID(), text: String) {
        self.id = id
        self.text = text
    }
}

/// Takes messages of the user to a run in progress.
///
/// Every message is either refused by `append(_:)`, or taken by the run before it
/// ends, unless the run fails or is cancelled.
public final class AgentInbox: Sendable {
    private struct State {
        var messages: [AgentUserMessage] = []
        var isClosed = false
    }

    private let state = Mutex(State())

    public init() {
    }

    /// Returns `false` if the run has ended, or is ending.
    public func append(_ message: AgentUserMessage) -> Bool {
        state.withLock { state in
            guard !state.isClosed else {
                return false
            }
            state.messages.append(message)
            return true
        }
    }

    var hasMessages: Bool {
        state.withLock { state in
            !state.messages.isEmpty
        }
    }

    func takeAll() -> [AgentUserMessage] {
        state.withLock { state in
            defer {
                state.messages.removeAll()
            }
            return state.messages
        }
    }

    /// Returns `false` if there is a message that the run has to handle first.
    ///
    /// NOTE: Checking and closing separately would lose a message in between.
    func closeIfEmpty() -> Bool {
        state.withLock { state in
            guard state.messages.isEmpty else {
                return false
            }
            state.isClosed = true
            return true
        }
    }

    func close() {
        state.withLock { state in
            state.isClosed = true
        }
    }
}

extension AgentUserMessage {
    /// Returned for a tool call that is outdated by a message.
    static let interruptionMessage = "Not executed, because the user sent a message."

    /// How the model gets this message.
    var prompt: String {
        "The user sent this message during your work:\n\(text)"
    }
}
