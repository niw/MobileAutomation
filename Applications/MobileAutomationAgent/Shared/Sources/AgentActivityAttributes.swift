//
//  AgentActivityAttributes.swift
//  Shared
//
//  Created by Yoshimasa Niwa on 5/19/26.
//

import ActivityKit
import Foundation

/// NOTE: This has no fixed attributes, because one activity covers all runs of
/// a voice call.
struct AgentActivityAttributes: ActivityAttributes {
    enum Phase: Codable {
        /// In a voice call, without any run yet.
        case waiting
        case running
        /// The agent needs an answer to `question`.
        case asking
        case succeeded
        case failed
        case stopped
    }

    struct Question: Codable, Hashable {
        var id: UUID
        var text: String
        var choices: [String]
    }

    struct ContentState: Codable, Hashable {
        var phase: Phase
        var statusText: String
        var goal: String?
        var lastUpdate: String?
        var question: Question?
        var step: Int = 0
        var isInCall: Bool = false
        /// Set when the voice call is connected.
        var callStartDate: Date?
    }
}
