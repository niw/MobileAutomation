//
//  LiveTranscript.swift
//  VoiceSupport
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation

public enum LiveSpeaker: Sendable, Hashable {
    case user
    case assistant
}

/// A piece of recognized speech. Times are milliseconds since the session
/// started.
public struct LiveTranscriptFragment: Sendable, Hashable {
    public var speaker: LiveSpeaker
    public var text: String
    public var start: Double
    public var end: Double

    public init(speaker: LiveSpeaker, text: String, start: Double, end: Double) {
        self.speaker = speaker
        self.text = text
        self.start = start
        self.end = end
    }
}

/// Groups fragments into utterances.
///
/// GPT-Live marks no end of a turn, and both sides may speak at the same time.
/// An utterance ends after a pause, or when the other side starts to speak
/// after it.
public struct LiveTranscript: Sendable {
    public struct Utterance: Sendable, Hashable, Identifiable {
        public var id: Int
        public var speaker: LiveSpeaker
        public var text: String
        public var start: Double
        public var end: Double
    }

    private static let maxPause: Double = 2000

    public private(set) var utterances: [Utterance] = []

    /// User speech that no request contains yet.
    private var pendingFragments: [LiveTranscriptFragment] = []

    public init() {
    }

    /// Returns the utterance that `fragment` started or extended.
    @discardableResult
    public mutating func append(_ fragment: LiveTranscriptFragment) -> Utterance {
        if fragment.speaker == .user {
            pendingFragments.append(fragment)
        }
        if let index = utterances.lastIndex(where: { $0.speaker == fragment.speaker }),
           isContinued(utterances[index], by: fragment)
        {
            utterances[index].text += fragment.text
            utterances[index].end = max(utterances[index].end, fragment.end)
            return utterances[index]
        }
        let utterance = Utterance(
            id: utterances.count,
            speaker: fragment.speaker,
            text: fragment.text,
            start: fragment.start,
            end: fragment.end
        )
        utterances.append(utterance)
        return utterance
    }

    /// Returns what the user said up to `offset` since the last request, or `nil`
    /// if there is nothing. Later speech stays for the next request.
    public mutating func takeRequest(until offset: Double) -> String? {
        let fragments = pendingFragments
            .filter { $0.start <= offset }
            .sorted { $0.start < $1.start }
        pendingFragments.removeAll { $0.start <= offset }
        var text = ""
        var end: Double?
        for fragment in fragments {
            if let end, fragment.start - end > Self.maxPause {
                text += "\n"
            }
            text += fragment.text
            end = fragment.end
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Returns the newest part of the conversation, one line for each utterance.
    public func conversation(maxLength: Int) -> String {
        let text = utterances
            .sorted { $0.start < $1.start }
            .map { utterance in
                let speaker = switch utterance.speaker {
                case .user: "User"
                case .assistant: "Assistant"
                }
                return "\(speaker): \(utterance.text.trimmingCharacters(in: .whitespacesAndNewlines))"
            }
            .joined(separator: "\n")
        return String(text.suffix(maxLength))
    }

    private func isContinued(_ utterance: Utterance, by fragment: LiveTranscriptFragment) -> Bool {
        guard fragment.start - utterance.end <= Self.maxPause else {
            return false
        }
        return !utterances.contains { other in
            other.speaker != utterance.speaker &&
                other.start >= utterance.end &&
                other.start < fragment.start
        }
    }
}
