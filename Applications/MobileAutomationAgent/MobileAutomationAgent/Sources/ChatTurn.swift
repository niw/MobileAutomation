//
//  ChatTurn.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation

/// The work of the agent for one message. This is one run.
struct ChatTurn: Identifiable, Codable {
    enum State: String, Codable {
        case running
        case succeeded
        /// The agent ended the work without reaching the goal.
        case unsuccessful
        /// The agent needs something from the user. The response continues the
        /// work in another turn.
        case waiting
        case failed
        case stopped
    }

    var id: UUID = .init()
    var request: String
    /// The turn whose work this one continues.
    var continuedTurnID: UUID?
    var startDate: Date = .now
    var endDate: Date?
    var state: State = .running
    var entries: [TurnEntry] = []
    /// How this ended, for the model and for a voice call.
    var outcome: String?

    var actionCount: Int {
        entries.count { $0.isAction }
    }

    /// What the agent is doing right now.
    var activity: String? {
        entries.lazy.reversed().compactMap(\.activity).first
    }

    var lastText: String? {
        for entry in entries.reversed() {
            if case .assistantText(let text) = entry.content {
                return text
            }
        }
        return nil
    }

    /// The sent actions, one line each.
    var actions: [String] {
        var failures: [String: String] = [:]
        for entry in entries {
            if case .toolResult(let id, _, let content, true) = entry.content {
                failures[id] = content
            }
        }
        return entries.compactMap { entry in
            guard entry.isAction, case .toolUse(let id, let name, let input) = entry.content else {
                return nil
            }
            let failure = failures[id].map { " (failed: \($0))" } ?? ""
            return "\(name) \(input.compactDescription)\(failure)"
        }
    }
}
