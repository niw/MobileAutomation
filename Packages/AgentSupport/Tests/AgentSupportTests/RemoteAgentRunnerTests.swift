//
//  RemoteAgentRunnerTests.swift
//  AgentSupportTests
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import AgentSupport
import Testing

private struct FakeClient: AgentClient {
    typealias ToolCall = (name: String, input: JSONValue)

    /// The tool calls of each response. The last one repeats.
    var responses: [[ToolCall]]

    func stream(
        system: String,
        messages: [AgentMessage],
        tools: [AgentTool],
        options: AgentCompletionOptions
    ) -> AsyncThrowingStream<AgentStreamEvent, any Error> {
        let index = messages.count { $0.role == .assistant }
        let calls = responses[min(index, responses.count - 1)]
        let content = calls.enumerated().map { offset, call in
            AgentContent.toolUse(id: "\(index)-\(offset)", name: call.name, input: call.input)
        }
        return AsyncThrowingStream { continuation in
            for item in content {
                continuation.yield(.content(item))
            }
            continuation.yield(.completed(AgentResponse(content: content, stopReason: .toolUse)))
            continuation.finish()
        }
    }
}

private final actor FakeDispatcher: ToolDispatcher {
    private(set) var names: [String] = []

    func dispatch(name: String, input: JSONValue) async -> ToolOutput {
        names.append(name)
        return .ok("ok")
    }

    func observe() async -> ToolOutput {
        .ok("screen")
    }
}

struct RemoteAgentRunnerTests {
    private static let click: FakeClient.ToolCall = ("click", .object([:]))

    private static func ask(_ question: String, _ choices: [String]) -> FakeClient.ToolCall {
        (
            agentAskToolName,
            .object([
                "question": .string(question),
                "choices": .array(choices.map { .string($0) }),
            ])
        )
    }

    private func run(
        _ responses: [[FakeClient.ToolCall]],
        maxSteps: Int = 5
    ) async -> (events: [AgentEvent], names: [String]) {
        let runner = RemoteAgentRunner(
            client: FakeClient(responses: responses),
            system: "",
            tools: [],
            options: AgentCompletionOptions(model: ""),
            maxSteps: maxSteps
        )
        let dispatcher = FakeDispatcher()
        var events: [AgentEvent] = []
        for await event in runner.run(goal: "", dispatcher: dispatcher) {
            events.append(event)
        }
        return await (events, dispatcher.names)
    }

    @Test
    func `question ends the run without the calls after it`() async {
        let result = await run([
            [Self.click],
            [Self.click, Self.ask(" Send it? ", ["Send", "Cancel"]), Self.click],
        ])
        guard case .question(let question) = result.events.last else {
            Issue.record("No question: \(result.events)")
            return
        }
        #expect(question == AgentQuestion(text: "Send it?", choices: ["Send", "Cancel"]))
        #expect(result.names == ["click", "click"])
    }

    @Test
    func `question after a failed call is not asked`() async {
        let result = await run([
            [Self.ask("", []), Self.ask("Really?", [])],
            [(agentDoneToolName, .object(["summary": .string("ok"), "success": .bool(true)]))],
        ])
        guard case .finished(_, "ok", true) = result.events.last else {
            Issue.record("Not finished: \(result.events)")
            return
        }
    }

    @Test
    func `too many choices are returned to the model`() async {
        let result = await run([
            [Self.ask("Which one?", ["A", "B", "C"])],
            [Self.ask("Which one?", [])],
        ])
        guard case .question(let question) = result.events.last else {
            Issue.record("No question: \(result.events)")
            return
        }
        #expect(question.choices.isEmpty)
        #expect(result.names.isEmpty)
    }

    @Test
    func `step limit ends the run`() async {
        let result = await run([[Self.click]], maxSteps: 3)
        guard case .stepLimitReached(3) = result.events.last else {
            Issue.record("No step limit: \(result.events)")
            return
        }
        #expect(result.names.count == 3)
    }
}
