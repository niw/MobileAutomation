//
//  RemoteAgentRunnerTests.swift
//  AgentSupportTests
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import AgentSupport
import Foundation
import Synchronization
import Testing

private final class FakeClient: AgentClient {
    typealias ToolCall = (name: String, input: JSONValue)

    /// The tool calls of each response, or none for plain text. The last one
    /// repeats.
    private let responses: [[ToolCall]]

    /// Called with the index of the response, before its content arrives.
    private let onResponse: @Sendable (Int) -> Void

    private let lastMessages = Mutex<[AgentMessage]>([])

    init(responses: [[ToolCall]], onResponse: @escaping @Sendable (Int) -> Void = { _ in }) {
        self.responses = responses
        self.onResponse = onResponse
    }

    /// The text of the user in the last request.
    var receivedTexts: [String] {
        lastMessages.withLock { messages in
            messages.filter { $0.role == .user }.flatMap(\.content).compactMap { content in
                if case .text(let text) = content {
                    return text
                }
                return nil
            }
        }
    }

    func stream(
        system: String,
        messages: [AgentMessage],
        tools: [AgentTool],
        options: AgentCompletionOptions
    ) -> AsyncThrowingStream<AgentStreamEvent, any Error> {
        lastMessages.withLock { $0 = messages }
        let index = messages.count { $0.role == .assistant }
        onResponse(index)
        let calls = responses[min(index, responses.count - 1)]
        var content = calls.enumerated().map { offset, call in
            AgentContent.toolUse(id: "\(index)-\(offset)", name: call.name, input: call.input)
        }
        if content.isEmpty {
            content.append(.text("Hello"))
        }
        return AsyncThrowingStream { [content] continuation in
            for item in content {
                continuation.yield(.content(item))
            }
            continuation.yield(.completed(AgentResponse(content: content, stopReason: calls.isEmpty ? .endTurn : .toolUse)))
            continuation.finish()
        }
    }
}

private final actor FakeDispatcher: ToolDispatcher {
    private(set) var names: [String] = []

    /// Called with the number of the call.
    private let onDispatch: @Sendable (Int) -> Void

    init(onDispatch: @escaping @Sendable (Int) -> Void = { _ in }) {
        self.onDispatch = onDispatch
    }

    func dispatch(name: String, input: JSONValue) async -> ToolOutput {
        names.append(name)
        onDispatch(names.count)
        switch name {
        case "end":
            return ToolOutput(content: "ok", endsRun: true)
        case "fail":
            return .error("failed")
        default:
            return .ok("ok")
        }
    }

    func observe() async -> ToolOutput {
        .ok("screen")
    }
}

private extension [AgentEvent] {
    var userMessages: [String] {
        compactMap { event in
            if case .userMessage(let message) = event {
                return message.text
            }
            return nil
        }
    }

    var isFinished: Bool {
        if case .finished = last {
            return true
        }
        return false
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

    private static let end: FakeClient.ToolCall = ("end", .object([:]))
    private static let fail: FakeClient.ToolCall = ("fail", .object([:]))
    private static let done: FakeClient.ToolCall = (
        agentDoneToolName,
        .object(["summary": .string("ok"), "success": .bool(true)])
    )

    private static func run(
        _ client: FakeClient,
        inbox: AgentInbox = AgentInbox(),
        dispatcher: FakeDispatcher = FakeDispatcher(),
        maxSteps: Int = 5
    ) async -> [AgentEvent] {
        let runner = RemoteAgentRunner(
            client: client,
            system: "",
            tools: [],
            options: AgentCompletionOptions(model: ""),
            maxSteps: maxSteps
        )
        var events: [AgentEvent] = []
        for await event in runner.run(goal: "", inbox: inbox, dispatcher: dispatcher) {
            events.append(event)
        }
        return events
    }

    private func run(
        _ responses: [[FakeClient.ToolCall]],
        maxSteps: Int = 5
    ) async -> (events: [AgentEvent], names: [String]) {
        let dispatcher = FakeDispatcher()
        let events = await Self.run(
            FakeClient(responses: responses),
            dispatcher: dispatcher,
            maxSteps: maxSteps
        )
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

    // MARK: - Tools that end the run

    @Test
    func `tool ends the run`() async {
        let result = await run([[Self.click, Self.end, Self.click]])
        guard case .endedByTool("end", _) = result.events.last else {
            Issue.record("Not ended: \(result.events)")
            return
        }
        #expect(result.names == ["click", "end"])
    }

    @Test
    func `tool after a failed call does not end the run`() async {
        let result = await run([[Self.fail, Self.end], [Self.done]])
        #expect(result.events.isFinished)
        #expect(result.names == ["fail"])
    }

    // MARK: - Messages during a run

    @Test
    func `message skips the remaining calls`() async {
        let inbox = AgentInbox()
        let client = FakeClient(responses: [[Self.click, Self.click, Self.click], [Self.done]])
        let dispatcher = FakeDispatcher { count in
            if count == 1 {
                #expect(inbox.append(AgentUserMessage(text: "Stop there")))
            }
        }
        let events = await Self.run(client, inbox: inbox, dispatcher: dispatcher)
        #expect(events.isFinished)
        #expect(events.userMessages == ["Stop there"])
        #expect(await dispatcher.names == ["click"])
        #expect(client.receivedTexts.count { $0.contains("Stop there") } == 1)
    }

    @Test(arguments: [
        [done],
        [ask("Send it?", [])],
        [end],
        [],
    ])
    func `message keeps the run from ending`(ending: [(name: String, input: JSONValue)]) async {
        let inbox = AgentInbox()
        let client = FakeClient(responses: [ending, [Self.click], [Self.done]]) { index in
            if index == 0 {
                #expect(inbox.append(AgentUserMessage(text: "Bluetooth too")))
            }
        }
        let dispatcher = FakeDispatcher()
        let events = await Self.run(client, inbox: inbox, dispatcher: dispatcher)
        #expect(events.isFinished)
        #expect(events.userMessages == ["Bluetooth too"])
        #expect(await dispatcher.names == ["click"])
        #expect(client.receivedTexts.count { $0.contains("Bluetooth too") } == 1)
    }

    @Test
    func `message during the ending tool keeps the run from ending`() async {
        let inbox = AgentInbox()
        let client = FakeClient(responses: [[Self.end], [Self.done]])
        let dispatcher = FakeDispatcher { _ in
            #expect(inbox.append(AgentUserMessage(text: "Wait")))
        }
        let events = await Self.run(client, inbox: inbox, dispatcher: dispatcher)
        #expect(events.isFinished)
        #expect(events.userMessages == ["Wait"])
    }

    @Test
    func `message resets the step limit`() async {
        let inbox = AgentInbox()
        let client = FakeClient(responses: [[Self.click]])
        let dispatcher = FakeDispatcher { count in
            if count == 3 {
                #expect(inbox.append(AgentUserMessage(text: "Go on")))
            }
        }
        let events = await Self.run(client, inbox: inbox, dispatcher: dispatcher, maxSteps: 3)
        guard case .stepLimitReached(3) = events.last else {
            Issue.record("No step limit: \(events)")
            return
        }
        #expect(await dispatcher.names.count == 6)
    }

    @Test
    func `message after the end is refused`() async {
        let inbox = AgentInbox()
        _ = await Self.run(FakeClient(responses: [[Self.done]]), inbox: inbox)
        #expect(!inbox.append(AgentUserMessage(text: "Too late")))
    }

    @Test
    func `every message is either taken or refused`() async {
        for _ in 0 ..< 50 {
            let inbox = AgentInbox()
            let sender = Task.detached {
                var accepted: [String] = []
                for index in 0 ..< 200 {
                    if inbox.append(AgentUserMessage(text: "\(index)")) {
                        accepted.append("\(index)")
                    }
                    await Task.yield()
                }
                return accepted
            }
            let events = await Self.run(FakeClient(responses: [[Self.click], [Self.done]]), inbox: inbox)
            let accepted = await sender.value
            #expect(events.isFinished)
            #expect(events.userMessages == accepted)
        }
    }
}
