//
//  SetupItem.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation

/// Something that the user has to prepare for the agent.
enum SetupItem: String, CaseIterable, Identifiable {
    case apiKey = "api_key"
    case controller
    case screenCapture = "screen_capture"
    case assistiveTouch = "assistive_touch"

    var id: String {
        rawValue
    }
}
