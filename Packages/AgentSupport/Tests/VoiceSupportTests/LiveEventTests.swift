//
//  LiveEventTests.swift
//  VoiceSupportTests
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation
import Testing
import VoiceSupport

struct LiveEventTests {
    private func decode(_ json: String) throws -> LiveServerEvent {
        try JSONDecoder().decode(LiveServerEvent.self, from: Data(json.utf8))
    }

    private func encode(_ event: LiveClientEvent) throws -> NSDictionary {
        let data = try JSONEncoder().encode(event)
        return try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    @Test
    func `decodes transcript`() throws {
        let event = try decode(
            #"{"type":"session.input_transcript.delta","event_id":"e","delta":"What is","start_ms":1000,"end_ms":1200}"#
        )
        #expect(event == .transcript(
            LiveTranscriptFragment(speaker: .user, text: "What is", start: 1000, end: 1200)
        ))
    }

    @Test
    func `decodes client delegation`() throws {
        let event = try decode(
            #"{"type":"session.delegation.created","offset_ms":1000,"delegation":{"id":"item_1","type":"delegation","target":"client"}}"#
        )
        #expect(event == .delegation(id: "item_1", offset: 1000))
    }

    @Test
    func `decodes error`() throws {
        let event = try decode(#"{"type":"error","error":{"code":"invalid_model","message":"No"}}"#)
        #expect(event == .error(code: "invalid_model", message: "No"))
    }

    @Test
    func `keeps unknown event`() throws {
        #expect(try decode(#"{"type":"session.usage.updated"}"#) == .other(type: "session.usage.updated"))
    }

    @Test
    func `encodes missing delegation as null`() throws {
        let event = try encode(.thinking(delegationID: nil, content: "Working"))
        #expect(event["type"] as? String == "session.thinking.append")
        #expect(event["delegation_id"] is NSNull)
        #expect(event["content"] as? String == "Working")
    }

    @Test
    func `encodes result`() throws {
        let event = try encode(.commentary(delegationID: "item_1", content: "Done"))
        #expect(event["type"] as? String == "session.commentary.append")
        #expect(event["delegation_id"] as? String == "item_1")
    }
}
