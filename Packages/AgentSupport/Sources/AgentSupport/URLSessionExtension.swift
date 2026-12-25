//
//  URLSessionExtension.swift
//  AgentSupport
//
//  Created by Yoshimasa Niwa on 5/19/26.
//

import Foundation

private extension URLError {
    /// Whether retrying the request might succeed. Covers transient transport
    /// failures — notably `.networkConnectionLost` from a stale pooled
    /// keep-alive connection — but not errors a retry can't fix.
    var isRetriable: Bool {
        switch code {
        case .networkConnectionLost,
             .timedOut,
             .cannotConnectToHost,
             .cannotFindHost,
             .dnsLookupFailed,
             .notConnectedToInternet:
            return true
        default:
            return false
        }
    }
}

public enum URLSessionExtensionError: Error, Sendable {
    case nonHTTPResponse
    case errorEvent(String)
    case httpStatus(code: Int, body: String)
}

extension JSONEncoder {
    /// NOTE: The key order of a dictionary varies between instances, and
    /// providers reuse a cached prompt only when it is rendered identically.
    static var agentRequest: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }
}

extension URLSession {
    /// Sends `body` as the JSON body of `request`, and streams the JSON payload
    /// of each server-sent event.
    ///
    /// Connection errors are retried only until the response starts. After that,
    /// the caller may have acted on events, so an error is final.
    func serverSentEvents(
        for body: some Encodable & Sendable,
        using request: URLRequest,
        maxRetries: Int = 3
    ) -> AsyncThrowingStream<JSONValue, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    var request = request
                    request.httpBody = try JSONEncoder.agentRequest.encode(body)
                    let bytes = try await self.bytes(for: request, maxRetries: maxRetries)
                    let decoder = JSONDecoder()
                    let prefix = "data:"
                    for try await line in bytes.lines where line.hasPrefix(prefix) {
                        let payload = Data(line.dropFirst(prefix.count).utf8)
                        try continuation.yield(decoder.decode(JSONValue.self, from: payload))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// Sends `request` and returns the response bytes for a 2xx status,
    /// retrying transient `URLError`s a few times.
    ///
    /// `URLSession` pools keep-alive connections. Between agent turns the
    /// connection sits idle long enough for the server to close it, and the
    /// next POST is written onto the dead socket, surfacing as
    /// `.networkConnectionLost`. An immediate retry opens a fresh connection
    /// and almost always succeeds.
    private func bytes(for request: URLRequest, maxRetries: Int) async throws -> AsyncBytes {
        var attempt = 0
        while true {
            do {
                let (bytes, response) = try await bytes(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw URLSessionExtensionError.nonHTTPResponse
                }
                guard (200 ..< 300).contains(http.statusCode) else {
                    var body = Data()
                    for try await byte in bytes {
                        body.append(byte)
                    }
                    let text = String(data: body, encoding: .utf8) ?? ""
                    throw URLSessionExtensionError.httpStatus(code: http.statusCode, body: text)
                }
                return bytes
            } catch let error as URLError where error.isRetriable && attempt < maxRetries {
                attempt += 1
                // First retry is effectively immediate (fresh connection); back
                // off slightly for the rest in case it's a real network blip.
                try await Task.sleep(for: .milliseconds(200 * attempt))
            }
        }
    }
}
