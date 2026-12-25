//
//  OpenAIClient.swift
//  AgentSupport
//
//  Created by Yoshimasa Niwa on 5/19/26.
//

import Foundation

/// `AgentClient` implementation that talks to the OpenAI Responses API
/// (`/v1/responses`) over plain `URLSession`. Used through
/// `RemoteAgentRunner` exactly like `AnthropicClient`. Create one for each run.
///
/// Responses API differs from the older Chat Completions API in two ways
/// that matter here:
/// - The conversation is sent as a flat list of "input items" rather than
///   role-tagged messages. Tool calls and tool results are siblings of
///   messages, not nested inside them.
/// - Function-call `arguments` are a JSON-encoded *string* in both
///   directions, not a nested JSON object.
///
/// Requests go over one WebSocket that stays open during the run, where each
/// turn sends only the new items. Without a working socket, they go over HTTP
/// with the full history.
public struct OpenAIClient: AgentClient {
    public var apiKey: String
    public var endpoint: URL
    public var organization: String?
    public var urlSession: URLSession
    public var maxRetries: Int

    private var connection: OpenAIWebSocketConnection

    public init(
        apiKey: String,
        endpoint: URL = URL(string: "https://api.openai.com/v1/responses")!,
        urlSession: URLSession = .shared,
        organization: String? = nil,
        maxRetries: Int = 3
    ) {
        self.apiKey = apiKey
        self.endpoint = endpoint
        self.organization = organization
        self.urlSession = urlSession
        self.maxRetries = maxRetries
        connection = OpenAIWebSocketConnection(
            request: Self.request(endpoint: endpoint, apiKey: apiKey, organization: organization),
            urlSession: urlSession
        )
    }

    public func prepare() async {
        await connection.connect()
    }

    /// Sends `system` and `tools` over the socket without asking for a response.
    public func warmUp(
        system: String,
        tools: [AgentTool],
        options: AgentCompletionOptions
    ) async {
        var body = Self.body(tools: tools, options: options)
        body["type"] = .string("response.create")
        body["generate"] = .bool(false)
        body["input"] = .array(Self.input(system: system, messages: []))
        await connection.warmUp(with: .object(body))
    }

    public func stream(
        system: String,
        messages: [AgentMessage],
        tools: [AgentTool],
        options: AgentCompletionOptions
    ) -> AsyncThrowingStream<AgentStreamEvent, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    try await receive(
                        system: system,
                        messages: messages,
                        body: Self.body(tools: tools, options: options),
                        continuation: continuation
                    )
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

    private func receive(
        system: String,
        messages: [AgentMessage],
        body: [String: JSONValue],
        continuation: AsyncThrowingStream<AgentStreamEvent, any Error>.Continuation
    ) async throws {
        await connection.finishWarmUp()
        // The second attempt opens a new socket and sends the full history.
        for _ in 0 ..< 2 {
            guard await connection.isAvailable else {
                break
            }
            var accumulator = ResponseAccumulator()
            do {
                var body = body
                if let previous = await connection.previousResponse {
                    body["previous_response_id"] = .string(previous.id)
                    body["input"] = .array(messages[previous.messageCount...].flatMap(Self.items))
                } else {
                    body["input"] = .array(Self.input(system: system, messages: messages))
                }
                body["type"] = .string("response.create")
                try await connection.send(.object(body))
                while true {
                    let event = try await connection.receive()
                    guard let streamEvent = try accumulator.append(event) else {
                        continue
                    }
                    if case .completed = streamEvent {
                        // The response itself follows `messages` in the history.
                        await connection.complete(
                            responseID: accumulator.responseID,
                            messageCount: messages.count + 1
                        )
                        continuation.yield(streamEvent)
                        return
                    }
                    continuation.yield(streamEvent)
                }
            } catch {
                await connection.fail()
                try Task.checkCancellation()
                // The runner may have acted on the content, so a retry could
                // repeat its input.
                guard accumulator.isEmpty else {
                    throw error
                }
            }
        }

        var body = body
        body["input"] = .array(Self.input(system: system, messages: messages))
        body["stream"] = .bool(true)
        var request = Self.request(endpoint: endpoint, apiKey: apiKey, organization: organization)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let events = urlSession.serverSentEvents(
            for: JSONValue.object(body),
            using: request,
            maxRetries: maxRetries
        )
        var accumulator = ResponseAccumulator()
        for try await event in events {
            if let streamEvent = try accumulator.append(event) {
                continuation.yield(streamEvent)
            }
        }
    }

    // MARK: - Request

    private static func request(endpoint: URL, apiKey: String, organization: String?) -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 120
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        if let organization {
            request.setValue(organization, forHTTPHeaderField: "OpenAI-Organization")
        }
        return request
    }

    private static func body(
        tools: [AgentTool],
        options: AgentCompletionOptions
    ) -> [String: JSONValue] {
        var body: [String: JSONValue] = [
            "model": .string(options.model),
            "max_output_tokens": .int(options.maxTokens),
            // Keeps screenshots from being stored on the server.
            "store": .bool(false),
        ]
        if !tools.isEmpty {
            body["tools"] = .array(tools.map(tool))
        }
        if let temperature = options.temperature {
            body["temperature"] = .double(temperature)
        }
        if let effort = options.effort {
            body["reasoning"] = .object(["effort": .string(effort.rawValue)])
        }
        if options.isFast {
            body["service_tier"] = .string("fast")
        }
        return body
    }

    private static func tool(_ tool: AgentTool) -> JSONValue {
        .object([
            "type": .string("function"),
            "name": .string(tool.name),
            "description": .string(tool.description),
            "parameters": tool.inputSchema,
            "strict": .bool(false),
        ])
    }

    private static func input(system: String, messages: [AgentMessage]) -> [JSONValue] {
        var input: [JSONValue] = []
        if !system.isEmpty {
            // Top-level `instructions` are never cached since GPT-6.2.
            input.append(message(role: "developer", content: [text(system)]))
        }
        return input + messages.flatMap(items)
    }

    private static func message(role: String, content: [JSONValue]) -> JSONValue {
        .object([
            "type": .string("message"),
            "role": .string(role),
            "content": .array(content),
        ])
    }

    private static func text(_ text: String, type: String = "input_text") -> JSONValue {
        .object(["type": .string(type), "text": .string(text)])
    }

    private static func image(_ image: ToolOutputImage) -> JSONValue {
        .object([
            "type": .string("input_image"),
            "image_url": .string("data:\(image.mediaType);base64,\(image.data.base64EncodedString())"),
            // The other detail levels may downscale the image, which shifts the
            // pixel coordinates that the model reads off it.
            "detail": .string("original"),
        ])
    }

    private static func items(_ message: AgentMessage) -> [JSONValue] {
        if let providerContent = message.providerContent {
            return providerContent
        }
        var items: [JSONValue] = []
        var blocks: [JSONValue] = []

        func flushBlocks() {
            if !blocks.isEmpty {
                items.append(Self.message(role: message.role.rawValue, content: blocks))
                blocks.removeAll()
            }
        }

        for content in message.content {
            switch content {
            case .text(let text):
                blocks.append(
                    Self.text(text, type: message.role == .user ? "input_text" : "output_text")
                )
            case .image(let image):
                blocks.append(Self.image(image))
            case .toolUse(let id, let name, let input):
                flushBlocks()
                items.append(
                    .object([
                        "type": .string("function_call"),
                        "call_id": .string(id),
                        "name": .string(name),
                        "arguments": .string(encodeArguments(input)),
                    ])
                )
            case .toolResult(let id, let content, _, let image):
                flushBlocks()
                var output = [text(content)]
                if let image {
                    output.append(Self.image(image))
                }
                items.append(
                    .object([
                        "type": .string("function_call_output"),
                        "call_id": .string(id),
                        "output": .array(output),
                    ])
                )
            }
        }
        flushBlocks()
        return items
    }

    private static func encodeArguments(_ input: JSONValue) -> String {
        // The Responses API expects function-call arguments as a JSON-encoded
        // string. Fall back to an empty object so the round-trip stays valid.
        guard let data = try? JSONEncoder().encode(input),
              let string = String(data: data, encoding: .utf8)
        else {
            return "{}"
        }
        return string
    }

    // MARK: - Response

    /// Collects the output items of a streamed response. The events are the same
    /// over WebSocket and HTTP.
    private struct ResponseAccumulator {
        private(set) var responseID: String?
        private var items: [JSONValue] = []
        private var content: [AgentContent] = []

        var isEmpty: Bool {
            items.isEmpty
        }

        mutating func append(_ event: JSONValue) throws -> AgentStreamEvent? {
            switch event["type"]?.stringValue {
            case "response.output_item.done":
                guard let item = event["item"] else {
                    return nil
                }
                items.append(item)
                guard let content = Self.content(of: item) else {
                    return nil
                }
                self.content.append(content)
                return .content(content)
            case "response.completed":
                responseID = event["response"]?["id"]?.stringValue
                let hasToolUse = content.contains { content in
                    if case .toolUse = content {
                        return true
                    }
                    return false
                }
                return completed(hasToolUse ? .toolUse : .endTurn)
            case "response.incomplete":
                responseID = event["response"]?["id"]?.stringValue
                let reason = event["response"]?["incomplete_details"]?["reason"]?.stringValue
                return completed(
                    reason == "max_output_tokens" ? .maxTokens : .other(reason ?? "incomplete")
                )
            case "response.failed":
                throw Self.error(event["response"]?["error"])
            case "error":
                throw Self.error(event["error"] ?? event)
            default:
                return nil
            }
        }

        private func completed(_ stopReason: AgentStopReason) -> AgentStreamEvent {
            .completed(
                AgentResponse(content: content, stopReason: stopReason, providerContent: items)
            )
        }

        private static func error(_ error: JSONValue?) -> any Error {
            URLSessionExtensionError.errorEvent(error?["message"]?.stringValue ?? "unknown")
        }

        private static func content(of item: JSONValue) -> AgentContent? {
            switch item["type"]?.stringValue {
            case "message":
                let texts = (item["content"]?.arrayValue ?? []).compactMap { block in
                    block["type"]?.stringValue == "output_text" ? block["text"]?.stringValue : nil
                }
                return .text(texts.joined(separator: "\n"))
            case "function_call":
                // An incomplete call was cut off by `max_output_tokens`.
                guard item["status"]?.stringValue != "incomplete" else {
                    return nil
                }
                let arguments = Data((item["arguments"]?.stringValue ?? "").utf8)
                return .toolUse(
                    id: item["call_id"]?.stringValue ?? "",
                    name: item["name"]?.stringValue ?? "",
                    // Not an object, so that no tool runs with default arguments.
                    input: (try? JSONDecoder().decode(JSONValue.self, from: arguments)) ?? .null
                )
            default:
                return nil
            }
        }
    }
}
