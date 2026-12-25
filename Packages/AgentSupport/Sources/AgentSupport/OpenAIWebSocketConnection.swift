//
//  OpenAIWebSocketConnection.swift
//  AgentSupport
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation

/// WebSocket to the Responses API, with the response that the next request can
/// continue from. The server keeps that response only as long as the socket.
final actor OpenAIWebSocketConnection {
    struct PreviousResponse {
        var id: String
        /// Number of messages that the server already has.
        var messageCount: Int
    }

    private static let maxFailures = 2
    private static let receiveTimeout: Duration = .seconds(120)
    private static let warmUpTimeout: Duration = .seconds(5)

    private let request: URLRequest
    private let urlSession: URLSession
    private var task: URLSessionWebSocketTask?
    private var failureCount = 0
    private var warmUpTask: Task<Void, Never>?
    private var canWarmUp = true

    private(set) var previousResponse: PreviousResponse?

    /// `false` after repeated failures, for example on a network that blocks
    /// WebSockets.
    var isAvailable: Bool {
        failureCount < Self.maxFailures
    }

    init(request: URLRequest, urlSession: URLSession) {
        var request = request
        if let url = request.url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.scheme = components.scheme == "http" ? "ws" : "wss"
            request.url = components.url
        }
        self.request = request
        self.urlSession = urlSession
    }

    deinit {
        task?.cancel(with: .normalClosure, reason: nil)
    }

    func connect() {
        _ = connectedTask()
    }

    /// Sends `event`, which generates nothing, and lets the first request
    /// continue from its response.
    func warmUp(with event: JSONValue) async {
        guard canWarmUp else {
            return
        }
        canWarmUp = false
        let warmUpTask = Task {
            do {
                try await send(event)
                while true {
                    let event = try await receive(timeout: Self.warmUpTimeout)
                    switch event["type"]?.stringValue {
                    case "response.completed":
                        complete(responseID: event["response"]?["id"]?.stringValue, messageCount: 0)
                        return
                    case "response.failed", "response.incomplete", "error":
                        fail()
                        return
                    default:
                        continue
                    }
                }
            } catch {
                fail()
            }
        }
        self.warmUpTask = warmUpTask
        await warmUpTask.value
    }

    /// Waits for a warm-up in progress, and prevents a later one from
    /// interfering with requests.
    func finishWarmUp() async {
        canWarmUp = false
        await warmUpTask?.value
    }

    func send(_ event: JSONValue) async throws {
        let data = try JSONEncoder.agentRequest.encode(event)
        try await connectedTask().send(.string(String(decoding: data, as: UTF8.self)))
    }

    func receive(timeout: Duration = receiveTimeout) async throws -> JSONValue {
        let task = connectedTask()
        let timeoutTask = Task {
            try await Task.sleep(for: timeout)
            task.cancel()
        }
        defer {
            timeoutTask.cancel()
        }
        let message = try await withTaskCancellationHandler {
            try await task.receive()
        } onCancel: {
            task.cancel()
        }
        let data = switch message {
        case .string(let string):
            Data(string.utf8)
        case .data(let data):
            data
        @unknown default:
            Data()
        }
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }

    func complete(responseID: String?, messageCount: Int) {
        failureCount = 0
        previousResponse = responseID.map { id in
            PreviousResponse(id: id, messageCount: messageCount)
        }
    }

    func fail() {
        failureCount += 1
        previousResponse = nil
        task?.cancel()
        task = nil
    }

    private func connectedTask() -> URLSessionWebSocketTask {
        if let task {
            return task
        }
        let task = urlSession.webSocketTask(with: request)
        // A completed response repeats its whole output in one message.
        task.maximumMessageSize = 16 * 1024 * 1024
        task.resume()
        self.task = task
        return task
    }
}
