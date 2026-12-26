//
//  LiveSessionRequest.swift
//  VoiceSupport
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation

/// Creates a GPT-Live session, by exchanging the WebRTC offer for an answer.
struct LiveSessionRequest {
    private struct Body: Encodable {
        struct Session: Encodable {
            struct Delegation: Encodable {
                var type = "client"
            }

            var model: String
            var instructions: String
            var delegation = Delegation()
            /// Requests to the agent are short, so an early reply costs little.
            var speechEagerness = "high"
            var store = false

            enum CodingKeys: String, CodingKey {
                case model
                case instructions
                case delegation
                case speechEagerness = "speech_eagerness"
                case store
            }
        }

        var session: Session
        var transport: Transport
    }

    private struct Transport: Codable {
        var type = "webrtc"
        var sdp: String
    }

    private struct Response: Decodable {
        var transport: Transport
    }

    private struct ErrorResponse: Decodable {
        struct Detail: Decodable {
            var message: String
        }

        var error: Detail
    }

    private static let url = URL(string: "https://api.openai.com/v1/live/sessions")!
    private static let timeout: TimeInterval = 20

    var apiKey: String
    var model: String
    var instructions: String

    func urlRequest(offer: String) throws -> URLRequest {
        var request = URLRequest(url: Self.url, timeoutInterval: Self.timeout)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            Body(
                session: Body.Session(model: model, instructions: instructions),
                transport: Transport(sdp: offer)
            )
        )
        return request
    }

    /// Returns the SDP answer.
    func answer(from data: Data, statusCode: Int) throws -> String {
        guard (200 ..< 300).contains(statusCode) else {
            let message = try? JSONDecoder().decode(ErrorResponse.self, from: data).error.message
            throw LiveSessionError.rejected(statusCode: statusCode, message: message)
        }
        return try JSONDecoder().decode(Response.self, from: data).transport.sdp
    }

    /// NOTE: This is not retried, because each accepted request starts a session
    /// that is billed.
    func send(offer: String, using urlSession: URLSession) async throws -> String {
        let (data, response) = try await urlSession.data(for: urlRequest(offer: offer))
        return try answer(from: data, statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
