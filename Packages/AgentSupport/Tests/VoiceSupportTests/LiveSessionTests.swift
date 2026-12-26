//
//  LiveSessionTests.swift
//  VoiceSupportTests
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation
import Synchronization
import Testing
import VoiceSupport

/// Rejects every request, after keeping it.
private final class RejectingURLProtocol: URLProtocol {
    static let lastRequest = Mutex<(request: URLRequest, body: Data)?>(nil)

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let body = request.bodyData
        Self.lastRequest.withLock { [request] in
            $0 = (request, body)
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"error":{"message":"Bad key"}}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
    }
}

struct LiveSessionTests {
    @Test
    func `offers audio and reports rejection`() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RejectingURLProtocol.self]
        let session = LiveSession(
            apiKey: "test-key",
            model: "test-model",
            instructions: "Be brief.",
            urlSession: URLSession(configuration: configuration)
        )
        await session.connect()

        await #expect(throws: LiveSessionError.rejected(statusCode: 401, message: "Bad key")) {
            for try await _ in session.events {
            }
        }

        let sent = try #require(RejectingURLProtocol.lastRequest.withLock { $0 })
        #expect(sent.request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
        let body = try #require(JSONSerialization.jsonObject(with: sent.body) as? [String: Any])
        let liveSession = try #require(body["session"] as? [String: Any])
        #expect(liveSession["model"] as? String == "test-model")
        #expect((liveSession["delegation"] as? [String: Any])?["type"] as? String == "client")
        let sdp = try #require((body["transport"] as? [String: Any])?["sdp"] as? String)
        #expect(sdp.contains("m=audio"))
        #expect(sdp.contains("m=application"))
        #expect(!sdp.contains("m=video"))
        #expect(sdp.contains("a=candidate"))
    }

    @Test
    func `ends without error when closed before start`() async throws {
        let session = LiveSession(apiKey: "", model: "", instructions: "")
        await session.close()
        await session.connect()
        for try await _ in session.events {
            Issue.record("Unexpected event")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func `exchanges events and closes`() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeLiveURLProtocol.self]
        let session = LiveSession(
            apiKey: "test-key",
            model: "test-model",
            instructions: "",
            urlSession: URLSession(configuration: configuration)
        )
        await session.connect()

        var events: [LiveServerEvent] = []
        for try await event in session.events {
            events.append(event)
            if case .delegation(let id, _) = event {
                await session.send(.thinking(delegationID: id, content: "Working"))
                await session.send(.commentary(delegationID: id, content: "Done"))
                await session.close()
            }
        }

        #expect(events == [
            .started,
            .transcript(LiveTranscriptFragment(speaker: .user, text: "Open Settings", start: 0, end: 900)),
            .delegation(id: "item_1", offset: 1000),
            .closed,
        ])
        #expect(FakeLiveURLProtocol.server.receivedTypes == [
            "session.thinking.append",
            "session.commentary.append",
            "session.close",
        ])
    }
}
