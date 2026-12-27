//
//  LanguageModelAgentRunner.swift
//  AgentSupport
//
//  Created by Yoshimasa Niwa on 5/19/26.
//

import Foundation
import FoundationModels

/// `AgentRunner` backed by Apple's on-device `FoundationModels` framework.
///
/// Unlike HTTP providers, `LanguageModelSession` is stateful: it manages the
/// conversation transcript internally, and the tool-call loop happens
/// inside a single `session.respond(to:)` call (the framework calls our
/// `Tool` implementations as needed). This runner therefore does not loop
/// — it builds the session once, calls `respond` once, and surfaces tool
/// events from inside the tool closures.
///
/// NOTE: A request in progress can't be changed. A message of the user is
/// therefore a part of the next tool output, or of another `respond`.
///
/// Tools that end the run, and the step limit, are signalled by throwing a
/// sentinel error inside the tool's `call(arguments:)`, which interrupts
/// `respond` and is caught here to emit the last event.
public struct LanguageModelAgentRunner: AgentRunner {
    public var system: String
    public var tools: [AgentTool]
    public var options: LanguageModelAgentOptions
    public var maxSteps: Int

    public init(
        system: String,
        tools: [AgentTool],
        options: LanguageModelAgentOptions = .init(),
        maxSteps: Int = 30
    ) {
        self.system = system
        self.tools = tools
        self.options = options
        self.maxSteps = maxSteps
    }

    public func run(
        goal: String,
        inbox: AgentInbox,
        dispatcher: any ToolDispatcher
    ) -> AsyncStream<AgentEvent> {
        AsyncStream<AgentEvent> { continuation in
            let task = Task.detached {
                await runOnce(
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

    private func runOnce(
        goal: String,
        inbox: AgentInbox,
        dispatcher: any ToolDispatcher,
        continuation: AsyncStream<AgentEvent>.Continuation
    ) async {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            break
        case .unavailable(let reason):
            continuation.yield(.error("Foundation Model unavailable: \(Self.describe(reason))"))
            return
        }

        let state = LanguageModelLoopState(maxSteps: maxSteps)

        let fmTools: [any Tool]
        do {
            fmTools = try tools.map { agentTool in
                try DynamicAgentTool(
                    agentTool: agentTool,
                    inbox: inbox,
                    dispatcher: dispatcher,
                    state: state,
                    continuation: continuation
                )
            }
        } catch {
            continuation.yield(.error("Failed to build tools: \(error)"))
            return
        }

        let session = LanguageModelSession(
            model: model,
            tools: fmTools,
            instructions: Instructions(system)
        )

        var generationOptions = GenerationOptions()
        if let temperature = options.temperature {
            generationOptions = GenerationOptions(temperature: temperature)
        }

        do {
            var prompt = goal
            repeat {
                let response = try await session.respond(
                    to: Prompt(prompt),
                    options: generationOptions
                )
                if !response.content.isEmpty {
                    continuation.yield(.assistantText(response.content))
                }
                prompt = await state.takeMessages(from: inbox, continuation: continuation)
            } while !prompt.isEmpty || !inbox.closeIfEmpty()
            continuation.yield(
                .finished(reason: .endTurn, summary: nil, success: nil)
            )
        } catch {
            // `LanguageModelSession.ToolCallError` wraps the error thrown
            // from `Tool.call`; unwrap to surface our sentinel.
            let underlyingError = (error as? LanguageModelSession.ToolCallError)?.underlyingError ?? error
            if let signal = underlyingError as? LanguageModelEndSignal {
                continuation.yield(signal.event)
            } else {
                continuation.yield(.error("LLM call failed: \(error)"))
            }
        }
    }

    private static func describe(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible:
            "device does not support Apple Intelligence"
        case .appleIntelligenceNotEnabled:
            "Apple Intelligence is not enabled in Settings"
        case .modelNotReady:
            "model not ready (still downloading)"
        @unknown default:
            "unavailable"
        }
    }
}

public struct LanguageModelAgentOptions: Sendable, Hashable {
    public var temperature: Double?

    public init(temperature: Double? = nil) {
        self.temperature = temperature
    }
}

/// Thrown from inside `DynamicAgentTool.call` when a tool ends the run, or when the per-run tool-call budget is exhausted, so that
/// `session.respond(to:)` short-circuits instead of letting the model keep
/// going.
struct LanguageModelEndSignal: Error {
    /// The last event of the run.
    var event: AgentEvent
}

/// Shared per-run state. Tracks tool-call count for the soft `maxSteps`
/// budget. `LanguageModelSession` may call tools concurrently, so this
/// has to be an actor.
actor LanguageModelLoopState {
    let maxSteps: Int
    private var stepCount: Int = 0
    /// Unlike `stepCount`, this never starts over, because it identifies calls.
    private var callCount: Int = 0

    init(maxSteps: Int) {
        self.maxSteps = maxSteps
    }

    /// Records one tool invocation. Returns the number of the call, or `nil` if
    /// the budget is exhausted.
    func bumpStep(inbox: AgentInbox) -> Int? {
        stepCount += 1
        if stepCount > maxSteps, inbox.closeIfEmpty() {
            return nil
        }
        callCount += 1
        return callCount
    }

    /// Returns the new messages of the user for the model, or an empty string.
    func takeMessages(
        from inbox: AgentInbox,
        continuation: AsyncStream<AgentEvent>.Continuation
    ) -> String {
        let messages = inbox.takeAll()
        if !messages.isEmpty {
            stepCount = 0
        }
        for message in messages {
            continuation.yield(.userMessage(message))
        }
        return messages.map(\.prompt).joined(separator: "\n")
    }
}

/// Generic `Tool` adapter: takes an `AgentTool` (name + description +
/// JSON-schema-shaped input schema) and exposes it to FoundationModels via
/// a dynamically-built `GenerationSchema`.
struct DynamicAgentTool: Tool {
    typealias Arguments = GeneratedContent
    typealias Output = String

    let name: String
    let description: String
    let parameters: GenerationSchema

    let inbox: AgentInbox
    let dispatcher: any ToolDispatcher
    let state: LanguageModelLoopState
    let continuation: AsyncStream<AgentEvent>.Continuation

    init(
        agentTool: AgentTool,
        inbox: AgentInbox,
        dispatcher: any ToolDispatcher,
        state: LanguageModelLoopState,
        continuation: AsyncStream<AgentEvent>.Continuation
    ) throws {
        name = agentTool.name
        description = agentTool.description
        self.inbox = inbox
        self.dispatcher = dispatcher
        self.state = state
        self.continuation = continuation

        let root = try GenerationSchemaConverter.objectSchema(
            name: agentTool.name + "Arguments",
            description: agentTool.description,
            schema: agentTool.inputSchema
        )
        parameters = try GenerationSchema(root: root, dependencies: [])
    }

    func call(arguments: GeneratedContent) async throws -> String {
        guard let step = await state.bumpStep(inbox: inbox) else {
            throw LanguageModelEndSignal(event: .stepLimitReached(state.maxSteps))
        }
        let useId = "fm_\(step)"
        let input = GenerationSchemaConverter.toJSONValue(arguments)
        continuation.yield(.toolUse(id: useId, name: name, input: input))

        let (output, ending) = await run(input)
        continuation.yield(.toolResult(toolUseId: useId, name: name, output: output))
        if let ending {
            throw LanguageModelEndSignal(event: ending)
        }

        let observation = await dispatcher.observe()
        continuation.yield(.observation(observation))
        let messages = await state.takeMessages(from: inbox, continuation: continuation)
        return [output.content, observation.content, messages]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// Returns the output, and the last event if the run ends with this call.
    private func run(_ input: JSONValue) async -> (output: ToolOutput, ending: AgentEvent?) {
        let interruption = ToolOutput.error(AgentUserMessage.interruptionMessage)
        if inbox.hasMessages {
            return (interruption, nil)
        }
        let output: ToolOutput
        let ending: AgentEvent
        switch name {
        case agentDoneToolName:
            output = .ok("acknowledged")
            ending = .finished(
                reason: .endTurn,
                summary: input["summary"]?.stringValue ?? "",
                success: input["success"]?.boolValue ?? true
            )
        case agentAskToolName:
            guard let question = AgentQuestion(input: input) else {
                return (.error(AgentQuestion.invalidMessage), nil)
            }
            output = .ok("acknowledged")
            ending = .question(question)
        default:
            output = await dispatcher.dispatch(name: name, input: input)
            guard output.endsRun, !output.isError else {
                return (output, nil)
            }
            ending = .endedByTool(name: name, input: input)
        }
        return inbox.closeIfEmpty() ? (output, ending) : (interruption, nil)
    }
}

/// Converts between our provider-neutral `JSONValue` schemas / payloads and
/// FoundationModels' `DynamicGenerationSchema` / `GeneratedContent`.
enum GenerationSchemaConverter {
    enum ConversionError: Error {
        case notAnObjectSchema
        case missingPropertyType(String)
        case unsupportedType(String)
        case missingArrayItems
    }

    /// Build an object schema from a JSON-Schema-shaped `JSONValue`.
    /// Expected shape:
    ///   { "type": "object", "properties": { ... }, "required": [ ... ] }
    static func objectSchema(
        name: String,
        description: String?,
        schema: JSONValue
    ) throws -> DynamicGenerationSchema {
        guard schema["type"]?.stringValue == "object",
              let properties = schema["properties"]?.objectValue
        else {
            throw ConversionError.notAnObjectSchema
        }
        let required = Set((schema["required"]?.arrayValue ?? []).compactMap(\.stringValue))

        var props: [DynamicGenerationSchema.Property] = []
        for (key, propertySchema) in properties {
            let propertyName = "\(name)_\(key)"
            let propertyDescription = propertySchema["description"]?.stringValue
            let propertySubSchema = try valueSchema(
                name: propertyName,
                description: propertyDescription,
                value: propertySchema
            )
            props.append(
                DynamicGenerationSchema.Property(
                    name: key,
                    description: propertyDescription,
                    schema: propertySubSchema,
                    isOptional: !required.contains(key)
                )
            )
        }
        return DynamicGenerationSchema(
            name: name,
            description: description,
            properties: props
        )
    }

    /// Build a schema for a single property value.
    private static func valueSchema(
        name: String,
        description: String?,
        value: JSONValue
    ) throws -> DynamicGenerationSchema {
        guard let type = value["type"]?.stringValue else {
            throw ConversionError.missingPropertyType(name)
        }
        switch type {
        case "string":
            if let enumValues = value["enum"]?.arrayValue {
                let choices = enumValues.compactMap(\.stringValue)
                return DynamicGenerationSchema(
                    name: name,
                    description: description,
                    anyOf: choices
                )
            }
            return DynamicGenerationSchema(type: String.self)
        case "integer":
            return DynamicGenerationSchema(type: Int.self)
        case "number":
            return DynamicGenerationSchema(type: Double.self)
        case "boolean":
            return DynamicGenerationSchema(type: Bool.self)
        case "array":
            guard let items = value["items"] else {
                throw ConversionError.missingArrayItems
            }
            let itemSchema = try valueSchema(
                name: "\(name)_item",
                description: nil,
                value: items
            )
            return DynamicGenerationSchema(arrayOf: itemSchema)
        case "object":
            return try objectSchema(name: name, description: description, schema: value)
        default:
            throw ConversionError.unsupportedType(type)
        }
    }

    /// Convert a `GeneratedContent` payload (the model's arguments to a
    /// tool call) back into our provider-neutral `JSONValue`.
    static func toJSONValue(_ content: GeneratedContent) -> JSONValue {
        switch content.kind {
        case .null:
            return .null
        case .bool(let value):
            return .bool(value)
        case .number(let value):
            if value.truncatingRemainder(dividingBy: 1) == 0,
               let intValue = Int(exactly: value)
            {
                return .int(intValue)
            }
            return .double(value)
        case .string(let value):
            return .string(value)
        case .array(let elements):
            return .array(elements.map(toJSONValue))
        case .structure(let properties, let orderedKeys):
            var dict: [String: JSONValue] = [:]
            for key in orderedKeys {
                if let value = properties[key] {
                    dict[key] = toJSONValue(value)
                }
            }
            return .object(dict)
        @unknown default:
            return .null
        }
    }
}
