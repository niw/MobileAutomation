//
//  FloatingTranscriptStyle.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation

/// What the floating window shows.
enum FloatingTranscriptStyle: String, CaseIterable, Identifiable {
    case currentStep
    case lastSteps

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .currentStep: "Current Step"
        case .lastSteps: "Last Steps"
        }
    }
}
