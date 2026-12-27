//
//  PictureInPictureContent.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import AgentSupport
import Foundation

/// What the floating window shows about a turn.
///
/// NOTE: The window is on top of other apps and in the screenshots of the agent.
/// It leaves out the arguments and results of tools, which can contain what the
/// agent types.
struct PictureInPictureContent: Equatable {
    enum Status: Equatable {
        case running(String)
        case waiting
        case succeeded
        case unsuccessful
        case failed
        case stopped
        /// There is a call, and no work yet.
        case inCall
    }

    struct Line: Equatable {
        enum Kind: Equatable {
            case request
            case text
            case action
            case question
            case error
        }

        var kind: Kind
        var text: String
        /// How many times in a row this happened.
        var count: Int = 1
    }

    static let maxLines = 3

    var status: Status
    /// The oldest one is the first.
    var lines: [Line]

    init(turn: ChatTurn?) {
        guard let turn else {
            status = .inCall
            lines = []
            return
        }
        status = Self.status(of: turn)
        lines = Array(Self.lines(of: turn).suffix(Self.maxLines))
    }

    private static func status(of turn: ChatTurn) -> Status {
        switch turn.state {
        case .running:
            // After the result of a tool, it is the model that takes time.
            if case .toolUse = turn.entries.last?.content, let activity = turn.entries.last?.activity {
                .running(activity)
            } else {
                .running("Thinking…")
            }
        case .waiting:
            .waiting
        case .succeeded:
            .succeeded
        case .unsuccessful:
            .unsuccessful
        case .failed:
            .failed
        case .stopped:
            .stopped
        }
    }

    private static func lines(of turn: ChatTurn) -> [Line] {
        var lines: [Line] = []
        for entry in turn.entries {
            guard var line = line(for: entry) else {
                continue
            }
            if let lastLine = lines.last, lastLine.kind == line.kind, lastLine.text == line.text {
                line.count = lastLine.count + 1
                lines.removeLast()
            }
            lines.append(line)
        }
        switch turn.state {
        case .succeeded, .unsuccessful:
            // The model may have said the same as its last text.
            if let outcome = turn.outcome.map(singleLine), !outcome.isEmpty, lines.last?.text != outcome {
                lines.append(Line(kind: .text, text: outcome))
            }
        case .running, .waiting, .failed, .stopped:
            break
        }
        return lines
    }

    private static func line(for entry: TurnEntry) -> Line? {
        let line: Line? = switch entry.content {
        case .message(let text):
            Line(kind: .request, text: singleLine(text))
        case .assistantText(let text):
            Line(kind: .text, text: singleLine(text))
        case .toolUse:
            entry.activity.map { Line(kind: .action, text: $0) }
        case .question(let text, _):
            Line(kind: .question, text: singleLine(text))
        case .error(let message):
            Line(kind: .error, text: singleLine(message))
        case .toolResult, .observation, .finished:
            nil
        }
        return line.flatMap { $0.text.isEmpty ? nil : $0 }
    }

    private static func singleLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
