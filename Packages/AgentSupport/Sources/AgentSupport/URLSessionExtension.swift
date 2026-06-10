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
    case httpStatus(code: Int, body: String)
}

extension URLSession {
    /// Encodes `body` as the JSON request body of `request`, sends it with
    /// transient-error retry, and decodes the 2xx JSON response.
    ///
    /// `request` carries the URL, method, and headers; its `httpBody` is filled
    /// in here. JSON coding runs off the calling actor so a request issued from
    /// `@MainActor` doesn't block the main thread. Throws
    /// `URLSessionExtensionError.httpStatus` for non-2xx responses and
    /// `URLSessionExtensionError.nonHTTPResponse` for a non-HTTP response.
    public func data<Request: Encodable & Sendable, Response: Decodable & Sendable>(
        for body: Request,
        using request: URLRequest,
        maxRetries: Int = 3
    ) async throws -> Response {
        try await Task.detached {
            var request = request
            request.httpBody = try JSONEncoder().encode(body)
            let data = try await self.data(for: request, maxRetries: maxRetries)
            return try JSONDecoder().decode(Response.self, from: data)
        }.value
    }

    /// Sends `request` and returns the response body for a 2xx status,
    /// retrying transient `URLError`s a few times.
    ///
    /// `URLSession` pools keep-alive connections. Between agent turns the
    /// connection sits idle long enough for the server to close it, and the
    /// next POST is written onto the dead socket, surfacing as
    /// `.networkConnectionLost`. An immediate retry opens a fresh connection
    /// and almost always succeeds.
    private func data(for request: URLRequest, maxRetries: Int) async throws -> Data {
        var attempt = 0
        while true {
            do {
                let (data, response) = try await data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw URLSessionExtensionError.nonHTTPResponse
                }
                guard (200 ..< 300).contains(http.statusCode) else {
                    let text = String(data: data, encoding: .utf8) ?? ""
                    throw URLSessionExtensionError.httpStatus(code: http.statusCode, body: text)
                }
                return data
            } catch let error as URLError where error.isRetriable && attempt < maxRetries {
                attempt += 1
                // First retry is effectively immediate (fresh connection); back
                // off slightly for the rest in case it's a real network blip.
                try await Task.sleep(for: .milliseconds(200 * attempt))
            }
        }
    }
}
