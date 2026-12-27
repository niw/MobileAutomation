//
//  AgentRunner.swift
//  AgentSupport
//
//  Created by Yoshimasa Niwa on 5/18/26.
//

import Foundation

public protocol ToolDispatcher: Sendable {
    /// Runs one tool call. The model may send several calls in one response.
    /// They run in order, and an error output skips the remaining ones.
    func dispatch(name: String, input: JSONValue) async -> ToolOutput

    /// Reports the state that the model needs to decide what to do next. Called
    /// before the first response and after the calls of each response.
    func observe() async -> ToolOutput
}

public struct ToolOutputImage: Sendable, Hashable {
    public var data: Data
    public var mediaType: String

    public init(data: Data, mediaType: String = "image/png") {
        self.data = data
        self.mediaType = mediaType
    }
}

public struct ToolOutput: Sendable, Hashable {
    public var content: String
    public var isError: Bool
    public var image: ToolOutputImage?
    /// Whether the run ends with this call. Ignored for an error.
    public var endsRun: Bool

    public init(content: String, isError: Bool = false, image: ToolOutputImage? = nil, endsRun: Bool = false) {
        self.content = content
        self.isError = isError
        self.image = image
        self.endsRun = endsRun
    }

    public static func ok(_ content: String, image: ToolOutputImage? = nil) -> ToolOutput {
        ToolOutput(content: content, isError: false, image: image)
    }

    public static func error(_ message: String) -> ToolOutput {
        ToolOutput(content: message, isError: true)
    }
}

public enum AgentEvent: Sendable {
    case assistantText(String)
    case toolUse(id: String, name: String, input: JSONValue)
    case toolResult(toolUseId: String, name: String, output: ToolOutput)
    case observation(ToolOutput)
    /// The model gets this message of the user with its next request.
    case userMessage(AgentUserMessage)
    case finished(reason: AgentStopReason, summary: String?, success: Bool?)
    /// The run ended, and needs an answer to go on in another one.
    case question(AgentQuestion)
    /// The run ended, because the output of this tool had `endsRun`.
    case endedByTool(name: String, input: JSONValue)
    /// The run ended after this number of steps without reaching the goal.
    case stepLimitReached(Int)
    case error(String)
}

/// Predefined tool name used to terminate the loop. Including this tool in
/// the `tools` array passed to the runner is optional — the runner intercepts
/// calls to it regardless.
public let agentDoneToolName = "done"

/// Provider-neutral runner that drives the `read → think → act → result` loop.
///
/// Two implementations are provided in this module:
/// - `RemoteAgentRunner` wraps an HTTP `AgentClient` (Anthropic Messages,
///   future OpenAI Responses, ...).
/// - `LanguageModelAgentRunner` uses Apple's on-device
///   `FoundationModels.LanguageModelSession`.
///
/// Implementations decide their own concurrency model — typically a detached
/// `Task` that feeds events into the returned `AsyncStream` and stops when the
/// stream is cancelled.
///
/// Messages in `inbox` interrupt the plan of the model, but not the run. A run
/// does not end before it has handled them.
public protocol AgentRunner: Sendable {
    func run(
        goal: String,
        inbox: AgentInbox,
        dispatcher: any ToolDispatcher
    ) -> AsyncStream<AgentEvent>
}

/// `AgentRunner` for remote providers (Anthropic, OpenAI, ...).
///
/// Runs the canonical loop:
///   1. Send the goal together with an observation of the initial state.
///   2. Stream a response, and dispatch each tool call as soon as it is
///      complete, while the rest of the response is still arriving.
///   3. Send the results with one observation of the outcome, and repeat until
///      the assistant ends the turn without tools, calls `done`, `ask` or
///      another tool that ends the run, or `maxSteps` is exhausted.
public struct RemoteAgentRunner: AgentRunner {
    public var client: any AgentClient
    public var system: String
    public var tools: [AgentTool]
    public var options: AgentCompletionOptions
    public var maxSteps: Int

    public init(
        client: any AgentClient,
        system: String,
        tools: [AgentTool],
        options: AgentCompletionOptions,
        maxSteps: Int = 30
    ) {
        self.client = client
        self.system = system
        self.tools = tools
        self.options = options
        self.maxSteps = maxSteps
    }

    /// Shortens the first response of a `run` that follows soon. `run` may be
    /// called before this returns.
    public func warmUp() async {
        await client.warmUp(system: system, tools: tools, options: options)
    }

    public func run(
        goal: String,
        inbox: AgentInbox,
        dispatcher: any ToolDispatcher
    ) -> AsyncStream<AgentEvent> {
        AsyncStream<AgentEvent> { continuation in
            let task = Task.detached {
                await runLoop(
                    goal: goal,
                    inbox: inbox,
                    dispatcher: dispatcher,
                    continuation: continuation
                )
                inbox.close()
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private static let maxInterruptions = 2

    private static let skippedMessage = "Not executed, because an earlier call failed. Look at the screenshot and plan again."

    private static let invalidDoneMessage = "Not executed, because the arguments are invalid."

    /// How the model ended the run.
    private enum Ending {
        case done(summary: String, success: Bool)
        case question(AgentQuestion)
        case tool(name: String, input: JSONValue)
    }

    /// What happened to the tool calls of one response.
    private struct Turn {
        var toolResults: [AgentContent] = []
        var executedCalls: [String] = []
        var hasFailed = false
        var ending: Ending?
    }

    private func runLoop(
        goal: String,
        inbox: AgentInbox,
        dispatcher: any ToolDispatcher,
        continuation: AsyncStream<AgentEvent>.Continuation
    ) async {
        async let preparation: Void = client.prepare()
        let initialObservation = await dispatcher.observe()
        continuation.yield(.observation(initialObservation))
        await preparation

        var messages: [AgentMessage] = [
            AgentMessage(role: .user, content: [.text(goal)] + Self.content(of: initialObservation))
        ]
        var interruptions = 0
        var step = 0

        while true {
            if Task.isCancelled {
                continuation.yield(.error("cancelled"))
                return
            }
            if step == maxSteps, inbox.closeIfEmpty() {
                continuation.yield(.stepLimitReached(maxSteps))
                return
            }
            let userMessages = inbox.takeAll()
            if !userMessages.isEmpty {
                // The last message is always one that the model has not got yet.
                messages[messages.count - 1].content += userMessages.map { .text($0.prompt) }
                for message in userMessages {
                    continuation.yield(.userMessage(message))
                }
                step = 0
            }
            step += 1

            var turn = Turn()
            let response: AgentResponse?
            do {
                response = try await receiveResponse(
                    to: messages,
                    turn: &turn,
                    inbox: inbox,
                    dispatcher: dispatcher,
                    continuation: continuation
                )
            } catch {
                guard !Task.isCancelled,
                      error is URLError || !turn.executedCalls.isEmpty,
                      interruptions < Self.maxInterruptions
                else {
                    continuation.yield(.error("LLM call failed: \(error)"))
                    return
                }
                interruptions += 1
                if turn.executedCalls.isEmpty {
                    continue
                }
                // The incomplete response can't be sent back, and asking again
                // without mentioning its calls would repeat their input.
                let observation = await dispatcher.observe()
                continuation.yield(.observation(observation))
                let text = """
                The connection was lost during your last response. These tool calls already ran. Do not repeat them:
                \(turn.executedCalls.joined(separator: "\n"))
                """
                messages.append(
                    AgentMessage(role: .user, content: [.text(text)] + Self.content(of: observation))
                )
                continue
            }
            interruptions = 0

            if let ending = turn.ending {
                if !turn.executedCalls.isEmpty {
                    // The model finished without seeing the outcome of these
                    // calls, so show it to the user.
                    await continuation.yield(.observation(dispatcher.observe()))
                }
                switch ending {
                case .done(let summary, let success):
                    continuation.yield(.finished(reason: .endTurn, summary: summary, success: success))
                case .question(let question):
                    continuation.yield(.question(question))
                case .tool(let name, let input):
                    continuation.yield(.endedByTool(name: name, input: input))
                }
                return
            }

            guard let response else {
                continuation.yield(.error("no response"))
                return
            }

            switch response.stopReason {
            case .endTurn, .toolUse, .stopSequence:
                break
            case .maxTokens, .other:
                continuation.yield(.error("model stopped early: \(response.stopReason)"))
                return
            }

            if turn.toolResults.isEmpty, inbox.closeIfEmpty() {
                // Model ended the turn without invoking tools.
                continuation.yield(
                    .finished(reason: response.stopReason, summary: nil, success: nil)
                )
                return
            }

            // Echo assistant content into the conversation history exactly as
            // received — the API requires this when feeding tool_results back.
            messages.append(
                AgentMessage(
                    role: .assistant,
                    content: response.content,
                    providerContent: response.providerContent
                )
            )
            let observation = await dispatcher.observe()
            continuation.yield(.observation(observation))
            messages.append(
                AgentMessage(
                    role: .user,
                    content: Self.attach(observation, to: turn.toolResults)
                )
            )
        }
    }

    /// Returns `nil` as soon as a call ends the run, without waiting for the rest
    /// of the response.
    private func receiveResponse(
        to messages: [AgentMessage],
        turn: inout Turn,
        inbox: AgentInbox,
        dispatcher: any ToolDispatcher,
        continuation: AsyncStream<AgentEvent>.Continuation
    ) async throws -> AgentResponse? {
        let events = client.stream(
            system: system,
            messages: messages,
            tools: tools,
            options: options
        )
        for try await event in events {
            try Task.checkCancellation()
            switch event {
            case .content(.text(let text)):
                if !text.isEmpty {
                    continuation.yield(.assistantText(text))
                }
            case .content(.toolUse(let id, let name, let input)):
                continuation.yield(.toolUse(id: id, name: name, input: input))
                let output = await run(name: name, input: input, turn: &turn, inbox: inbox, dispatcher: dispatcher)
                continuation.yield(.toolResult(toolUseId: id, name: name, output: output))
                turn.toolResults.append(
                    .toolResult(
                        toolUseId: id,
                        content: output.content,
                        isError: output.isError,
                        image: output.image
                    )
                )
                if turn.ending != nil {
                    return nil
                }
            case .content:
                // The assistant should not produce images or tool results.
                continue
            case .completed(let response):
                return response
            }
        }
        try Task.checkCancellation()
        throw URLError(.networkConnectionLost)
    }

    private func run(
        name: String,
        input: JSONValue,
        turn: inout Turn,
        inbox: AgentInbox,
        dispatcher: any ToolDispatcher
    ) async -> ToolOutput {
        if inbox.hasMessages {
            return .error(AgentUserMessage.interruptionMessage)
        }
        if turn.hasFailed {
            return .error(Self.skippedMessage)
        }
        if name == agentDoneToolName {
            guard input.objectValue != nil else {
                turn.hasFailed = true
                return .error(Self.invalidDoneMessage)
            }
            guard inbox.closeIfEmpty() else {
                return .error(AgentUserMessage.interruptionMessage)
            }
            turn.ending = .done(
                summary: input["summary"]?.stringValue ?? "",
                success: input["success"]?.boolValue ?? true
            )
            return .ok("acknowledged")
        }
        if name == agentAskToolName {
            guard let question = AgentQuestion(input: input) else {
                turn.hasFailed = true
                return .error(AgentQuestion.invalidMessage)
            }
            guard inbox.closeIfEmpty() else {
                return .error(AgentUserMessage.interruptionMessage)
            }
            turn.ending = .question(question)
            return .ok("acknowledged")
        }
        let output = await dispatcher.dispatch(name: name, input: input)
        if output.endsRun, !output.isError {
            guard inbox.closeIfEmpty() else {
                return .error(AgentUserMessage.interruptionMessage)
            }
            turn.ending = .tool(name: name, input: input)
            return output
        }
        turn.executedCalls.append("- \(name): \(output.content)")
        turn.hasFailed = output.isError
        return output
    }

    private static func content(of observation: ToolOutput) -> [AgentContent] {
        var content: [AgentContent] = [.text(observation.content)]
        if let image = observation.image {
            content.append(.image(image))
        }
        return content
    }

    /// Adds `observation` to the last successful result. Anthropic accepts only
    /// text in an error result, so without a successful one it follows the
    /// results as separate content.
    private static func attach(
        _ observation: ToolOutput,
        to toolResults: [AgentContent]
    ) -> [AgentContent] {
        var toolResults = toolResults
        for index in toolResults.indices.reversed() {
            guard case .toolResult(let id, let content, false, _) = toolResults[index] else {
                continue
            }
            toolResults[index] = .toolResult(
                toolUseId: id,
                content: "\(content)\n\(observation.content)",
                isError: false,
                image: observation.image
            )
            return toolResults
        }
        return toolResults + Self.content(of: observation)
    }
}
