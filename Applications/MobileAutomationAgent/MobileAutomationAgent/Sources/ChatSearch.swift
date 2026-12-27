//
//  ChatSearch.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation

/// Finds the parts of the chat that have the most keywords.
struct ChatSearch {
    /// The messages of one turn, or a message without any turn.
    private struct Match {
        var date: Date
        /// How many of the keywords this has.
        var score: Int
        var lines: [String]
    }

    private static let maxMatches = 8
    private static let maxTranscriptLines = 5
    private static let maxLineLength = 600

    private let keywords: [String]
    private let excludedTurnID: ChatTurn.ID?
    private var matches: [Match] = []

    /// `excludedTurnID` is the turn that searches, which has the keywords itself.
    init(keywords: [String], excludedTurnID: ChatTurn.ID? = nil) {
        self.keywords = keywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        self.excludedTurnID = excludedTurnID
    }

    mutating func add(_ day: ChatDay) {
        let turns = Dictionary(day.turns.map { ($0.id, $0) }) { first, _ in first }
        // Items without a turn stand for themselves.
        let groups = Dictionary(grouping: day.items) { $0.turnID ?? $0.id }
        for (id, items) in groups where id != excludedTurnID {
            guard let date = items.first?.date else {
                continue
            }
            let messages = items.compactMap(ChatPrompt.line)
            let transcript = turns[id].map(Self.lines) ?? []
            let foundKeywords = keywords.filter { keyword in
                messages.contains { Self.matches($0, keyword) } || transcript.contains { Self.matches($0, keyword) }
            }
            guard !foundKeywords.isEmpty else {
                continue
            }
            let details = transcript.filter { line in
                foundKeywords.contains { Self.matches(line, $0) }
            }
            matches.append(
                Match(
                    date: date,
                    score: foundKeywords.count,
                    lines: (messages + details.prefix(Self.maxTranscriptLines).map { "  Work: \($0)" })
                        .map { String($0.prefix(Self.maxLineLength)) }
                )
            )
        }
    }

    /// The best matches for the model, oldest first.
    var result: String {
        let best = matches
            .sorted { ($0.score, $0.date) > ($1.score, $1.date) }
            .prefix(Self.maxMatches)
            .sorted { $0.date < $1.date }
        guard !best.isEmpty else {
            return "Nothing found. Try other keywords, or tell the user that you don't know."
        }
        return best.map { $0.lines.joined(separator: "\n") }.joined(separator: "\n\n")
    }

    private static func matches(_ text: String, _ keyword: String) -> Bool {
        text.range(of: keyword, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil
    }

    private static func lines(of turn: ChatTurn) -> [String] {
        turn.entries.compactMap { entry in
            switch entry.content {
            case .assistantText(let text):
                text
            case .toolUse(_, let name, let input):
                entry.isAction ? "\(name) \(input.compactDescription)" : nil
            case .message, .toolResult, .observation, .question, .finished, .error:
                nil
            }
        }
    }
}
