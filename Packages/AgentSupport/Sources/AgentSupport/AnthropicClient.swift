//
//  AnthropicClient.swift
//  AgentSupport
//
//  Created by Yoshimasa Niwa on 5/18/26.
//

import Foundation

/// `AgentClient` implementation that talks to the Anthropic Messages API
/// over plain `URLSession`. No third-party SDK dependency.
public struct AnthropicClient: AgentClient {
    public var apiKey: String
    public var endpoint: URL
    public var anthropicVersion: String
    public var urlSession: URLSession
    public var maxRetries: Int

    public init(
        apiKey: String,
        endpoint: URL = URL(string: "https://api.anthropic.com/v1/messages")!,
        urlSession: URLSession = .shared,
        anthropicVersion: String = "2023-06-01",
        maxRetries: Int = 3
    ) {
        self.apiKey = apiKey
        self.endpoint = endpoint
        self.anthropicVersion = anthropicVersion
        self.urlSession = urlSession
        self.maxRetries = maxRetries
    }

    public func stream(
        system: String,
        messages: [AgentMessage],
        tools: [AgentTool],
        options: AgentCompletionOptions
    ) -> AsyncThrowingStream<AgentStreamEvent, any Error> {
        var body = Self.body(system: system, messages: messages, tools: tools, options: options)
        body["stream"] = .bool(true)
        // Caches everything up to the last block, so that each turn only
        // processes what the previous one didn't have.
        body["cache_control"] = Self.cacheControl
        let request = request()
        let events = urlSession.serverSentEvents(
            for: JSONValue.object(body),
            using: request,
            maxRetries: maxRetries
        )
        return AsyncThrowingStream { continuation in
            let task = Task.detached {
                do {
                    var accumulator = ResponseAccumulator()
                    for try await event in events {
                        if let event = try accumulator.append(event) {
                            continuation.yield(event)
                        }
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

    /// Writes `tools` and `system` to the prompt cache.
    public func warmUp(
        system: String,
        tools: [AgentTool],
        options: AgentCompletionOptions
    ) async {
        let placeholder = AgentMessage(role: .user, content: [.text("warmup")])
        var body = Self.body(system: system, messages: [placeholder], tools: tools, options: options)
        body["max_tokens"] = .int(0)
        var request = request()
        request.httpBody = try? JSONEncoder.agentRequest.encode(JSONValue.object(body))
        _ = try? await urlSession.data(for: request)
    }

    // MARK: - Request

    private static let cacheControl: JSONValue = .object(["type": .string("ephemeral")])

    private func request() -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
        return request
    }

    private static func body(
        system: String,
        messages: [AgentMessage],
        tools: [AgentTool],
        options: AgentCompletionOptions
    ) -> [String: JSONValue] {
        var body: [String: JSONValue] = [
            "model": .string(options.model),
            "max_tokens": .int(options.maxTokens),
            // The API accepts no empty message, but the model may send one.
            "messages": .array(messages.filter { !$0.content.isEmpty }.map(message)),
        ]
        if !system.isEmpty {
            // Also covers `tools`, which come before `system` in the prompt.
            body["system"] = .array([
                .object([
                    "type": .string("text"),
                    "text": .string(system),
                    "cache_control": cacheControl,
                ]),
            ])
        }
        if !tools.isEmpty {
            body["tools"] = .array(tools.map(tool))
        }
        if let temperature = options.temperature {
            body["temperature"] = .double(temperature)
        }
        if let effort = options.effort {
            body["output_config"] = .object(["effort": .string(effort.rawValue)])
        }
        if options.isFast {
            body["speed"] = .string("fast")
        }
        return body
    }

    private static func tool(_ tool: AgentTool) -> JSONValue {
        .object([
            "name": .string(tool.name),
            "description": .string(tool.description),
            "input_schema": tool.inputSchema,
        ])
    }

    private static func message(_ message: AgentMessage) -> JSONValue {
        .object([
            "role": .string(message.role.rawValue),
            "content": .array(message.providerContent ?? message.content.map(block)),
        ])
    }

    private static func block(_ content: AgentContent) -> JSONValue {
        switch content {
        case .text(let text):
            return .object(["type": .string("text"), "text": .string(text)])
        case .image(let image):
            return .object([
                "type": .string("image"),
                "source": .object([
                    "type": .string("base64"),
                    "media_type": .string(image.mediaType),
                    "data": .string(image.data.base64EncodedString()),
                ]),
            ])
        case .toolUse(let id, let name, let input):
            return .object([
                "type": .string("tool_use"),
                "id": .string(id),
                "name": .string(name),
                "input": input,
            ])
        case .toolResult(let id, let content, let isError, let image):
            var blocks = [block(.text(content))]
            if let image {
                blocks.append(block(.image(image)))
            }
            var result: [String: JSONValue] = [
                "type": .string("tool_result"),
                "tool_use_id": .string(id),
                "content": .array(blocks),
            ]
            if isError {
                result["is_error"] = .bool(true)
            }
            return .object(result)
        }
    }

    // MARK: - Response

    /// Rebuilds the content blocks of a streamed response.
    private struct ResponseAccumulator {
        private var blocks: [[String: JSONValue]] = []
        private var partialInput = ""
        private var content: [AgentContent] = []
        private var stopReason: AgentStopReason = .other("unknown")

        mutating func append(_ event: JSONValue) throws -> AgentStreamEvent? {
            switch event["type"]?.stringValue {
            case "content_block_start":
                blocks.append(event["content_block"]?.objectValue ?? [:])
                partialInput = ""
                return nil
            case "content_block_delta":
                if let delta = event["delta"] {
                    apply(delta)
                }
                return nil
            case "content_block_stop":
                guard let block = finishBlock() else {
                    return nil
                }
                content.append(block)
                return .content(block)
            case "message_delta":
                if let reason = event["delta"]?["stop_reason"]?.stringValue {
                    stopReason = Self.stopReason(reason)
                }
                return nil
            case "message_stop":
                return .completed(
                    AgentResponse(
                        content: content,
                        stopReason: stopReason,
                        providerContent: blocks.map(JSONValue.object)
                    )
                )
            case "error":
                let message = event["error"]?["message"]?.stringValue ?? "unknown"
                throw URLSessionExtensionError.errorEvent(message)
            default:
                return nil
            }
        }

        private mutating func apply(_ delta: JSONValue) {
            guard !blocks.isEmpty else {
                return
            }
            switch delta["type"]?.stringValue {
            case "text_delta":
                appendText(of: delta, for: "text")
            case "thinking_delta":
                appendText(of: delta, for: "thinking")
            case "signature_delta":
                appendText(of: delta, for: "signature")
            case "input_json_delta":
                partialInput += delta["partial_json"]?.stringValue ?? ""
            default:
                break
            }
        }

        private mutating func appendText(of delta: JSONValue, for key: String) {
            let index = blocks.count - 1
            let text = blocks[index][key]?.stringValue ?? ""
            blocks[index][key] = .string(text + (delta[key]?.stringValue ?? ""))
        }

        private mutating func finishBlock() -> AgentContent? {
            guard let block = blocks.last else {
                return nil
            }
            switch block["type"]?.stringValue {
            case "text":
                return .text(block["text"]?.stringValue ?? "")
            case "tool_use":
                var input = block["input"] ?? .object([:])
                if !partialInput.isEmpty {
                    let decoded = try? JSONDecoder().decode(
                        JSONValue.self,
                        from: Data(partialInput.utf8)
                    )
                    if let decoded {
                        blocks[blocks.count - 1]["input"] = decoded
                    }
                    // Not an object, so that no tool runs with default arguments.
                    input = decoded ?? .null
                }
                return .toolUse(
                    id: block["id"]?.stringValue ?? "",
                    name: block["name"]?.stringValue ?? "",
                    input: input
                )
            default:
                return nil
            }
        }

        private static func stopReason(_ value: String) -> AgentStopReason {
            switch value {
            case "end_turn":
                .endTurn
            case "tool_use":
                .toolUse
            case "max_tokens":
                .maxTokens
            case "stop_sequence":
                .stopSequence
            default:
                .other(value)
            }
        }
    }
}
