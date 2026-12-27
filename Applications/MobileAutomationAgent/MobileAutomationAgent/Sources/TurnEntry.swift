//
//  TurnEntry.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import AgentSupport
import Foundation

/// A step of a turn, for the transcript.
struct TurnEntry: Identifiable, Codable {
    enum Content: Codable {
        case message(String)
        case assistantText(String)
        case toolUse(id: String, name: String, input: JSONValue)
        case toolResult(id: String, name: String, content: String, isError: Bool)
        case observation(content: String, isError: Bool, hasImage: Bool)
        case question(text: String, choices: [String])
        case finished(summary: String?, success: Bool?, stopReason: String)
        case error(String)
    }

    var id: UUID = .init()
    var content: Content

    /// Whether this did something, unlike a call that only ends the turn.
    var isAction: Bool {
        guard case .toolUse(_, let name, _) = content else {
            return false
        }
        return ![agentDoneToolName, agentAskToolName, agentSetupToolName, agentSearchToolName].contains(name)
    }

    /// What the agent is doing, in a few words. `nil` if this does not tell.
    var activity: String? {
        switch content {
        case .assistantText(let text):
            text
        case .toolUse(_, let name, let input):
            Self.activity(of: name, input: input)
        case .message, .toolResult, .observation, .question, .finished, .error:
            nil
        }
    }

    private static func activity(of toolName: String, input: JSONValue) -> String? {
        switch toolName {
        case "open_app":
            "Opening \(input["name"]?.stringValue ?? "an app")…"
        case "mouse_click":
            "Tapping…"
        case "mouse_move_to":
            "Moving the pointer…"
        case "mouse_scroll":
            "Scrolling…"
        case "keyboard_type_text":
            "Typing…"
        case "keyboard_tap_key", "keyboard_send_shortcut", "keyboard_toggle_software_keyboard":
            "Pressing a key…"
        case agentSearchToolName:
            "Searching the chat…"
        case "screen_capture":
            "Looking at the screen…"
        default:
            nil
        }
    }
}

extension JSONValue {
    var compactDescription: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        guard let data = try? encoder.encode(self),
              let string = String(data: data, encoding: .utf8)
        else {
            return "{}"
        }
        return string
    }
}
