//
//  VoiceRun.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation

/// What a voice call knows about a run of the agent.
struct VoiceRun {
    private static let maxDescribedActions = 20

    /// `nil` for a run that was not started by voice.
    var delegationID: String?
    var request: String
    var actions: [String] = []
    var lastText: String?
    var outcome: String?

    var actionList: String {
        actions.suffix(Self.maxDescribedActions)
            .map { "- \($0)" }
            .joined(separator: "\n")
    }
}
