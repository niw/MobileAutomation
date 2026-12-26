//
//  LiveEvent.swift
//  VoiceSupport
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation

public enum LiveServerEvent: Sendable, Hashable {
    case started
    case transcript(LiveTranscriptFragment)
    /// GPT-Live asks the app to do something. `offset` is the time in the
    /// session in milliseconds. What to do is only in the transcript.
    case delegation(id: String, offset: Double)
    case closed
    case error(code: String?, message: String)
    case other(type: String)
}

extension LiveServerEvent: Decodable {
    private enum CodingKeys: String, CodingKey {
        case type
        case delta
        case start = "start_ms"
        case end = "end_ms"
        case offset = "offset_ms"
        case delegation
        case error
    }

    private struct Delegation: Decodable {
        var id: String
        var target: String
    }

    private struct ErrorDetail: Decodable {
        var code: String?
        var message: String?
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "session.started":
            self = .started
        case "session.input_transcript.delta", "session.output_transcript.delta":
            self = try .transcript(
                LiveTranscriptFragment(
                    speaker: type == "session.input_transcript.delta" ? .user : .assistant,
                    text: container.decode(String.self, forKey: .delta),
                    start: container.decode(Double.self, forKey: .start),
                    end: container.decode(Double.self, forKey: .end)
                )
            )
        case "session.delegation.created":
            let delegation = try container.decode(Delegation.self, forKey: .delegation)
            guard delegation.target == "client" else {
                self = .other(type: type)
                return
            }
            self = try .delegation(
                id: delegation.id,
                offset: container.decode(Double.self, forKey: .offset)
            )
        case "session.closed":
            self = .closed
        case "error":
            let detail = try container.decode(ErrorDetail.self, forKey: .error)
            self = .error(code: detail.code, message: detail.message ?? "Unknown error")
        default:
            self = .other(type: type)
        }
    }
}

public enum LiveClientEvent: Sendable, Hashable {
    /// Something GPT-Live should know, without saying it right away.
    /// `delegationID` is `nil` when it belongs to no delegation.
    case thinking(delegationID: String?, content: String)
    /// Something GPT-Live should say in its own words.
    case commentary(delegationID: String?, content: String)
    case close
}

extension LiveClientEvent: Encodable {
    private enum CodingKeys: String, CodingKey {
        case type
        case eventID = "event_id"
        case delegationID = "delegation_id"
        case content
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(UUID().uuidString, forKey: .eventID)
        switch self {
        case .thinking(let delegationID, let content):
            try container.encode("session.thinking.append", forKey: .type)
            // The API requires the key, with `null` for no delegation.
            try container.encode(delegationID, forKey: .delegationID)
            try container.encode(content, forKey: .content)
        case .commentary(let delegationID, let content):
            try container.encode("session.commentary.append", forKey: .type)
            try container.encode(delegationID, forKey: .delegationID)
            try container.encode(content, forKey: .content)
        case .close:
            try container.encode("session.close", forKey: .type)
        }
    }
}
