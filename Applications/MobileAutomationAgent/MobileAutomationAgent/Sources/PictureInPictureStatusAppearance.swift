//
//  PictureInPictureStatusAppearance.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

extension PictureInPictureContent.Status {
    var title: String {
        switch self {
        case .running(_, let activity): activity
        case .waiting: "Waiting for You"
        case .succeeded: "Done"
        case .unsuccessful: "Not Done"
        case .failed: "Failed"
        case .stopped: "Stopped"
        case .inCall: "In Call"
        }
    }

    var systemImage: String {
        switch self {
        case .running(let action, _): action.systemImage
        case .waiting: "questionmark.circle.fill"
        case .succeeded: "checkmark.circle.fill"
        case .unsuccessful: "exclamationmark.circle.fill"
        case .failed: "xmark.octagon.fill"
        case .stopped: "stop.circle.fill"
        case .inCall: "phone.fill"
        }
    }

    var color: Color {
        switch self {
        case .running: .blue
        case .waiting, .unsuccessful: .orange
        case .succeeded, .inCall: .green
        case .failed: .red
        case .stopped: .gray
        }
    }
}

private extension PictureInPictureContent.Action {
    var systemImage: String {
        switch self {
        case .thinking: "sparkles"
        case .openingApp: "square.grid.2x2.fill"
        case .pointing: "cursorarrow"
        case .tapping: "cursorarrow.click"
        case .scrolling: "arrow.up.and.down"
        case .typing: "keyboard.fill"
        case .searching: "magnifyingglass"
        case .looking: "eye.fill"
        }
    }
}
