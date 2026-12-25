//
//  AgentService.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/18/26.
//

import AgentSupport
import Foundation
import MobileAutomationSupport
import Observation
import UIKit

enum ConnectionState {
    case disconnected
    case connecting
    case connected(deviceName: String)
    case failed(message: String)
}

enum AgentRunState {
    case idle
    case running
    case finished(success: Bool, summary: String?)
    case failed(message: String)
}

enum TurnEntry: Identifiable {
    case userGoal(id: UInt64, text: String)
    case assistantText(id: UInt64, text: String)
    case toolUse(id: UInt64, useId: String, name: String, input: JSONValue)
    case toolResult(id: UInt64, useId: String, name: String, content: String, isError: Bool)
    case observation(id: UInt64, content: String, isError: Bool, image: UIImage?)
    case finished(id: UInt64, summary: String?, success: Bool?, stopReason: String)
    case error(id: UInt64, message: String)

    var id: UInt64 {
        switch self {
        case .userGoal(let id, _),
             .assistantText(let id, _),
             .toolUse(let id, _, _, _),
             .toolResult(let id, _, _, _, _),
             .observation(let id, _, _, _),
             .finished(let id, _, _, _),
             .error(let id, _):
            id
        }
    }
}

typealias ScreenCapture = @Sendable () async -> ScreenBitmap?

typealias ScreenSettle = @Sendable (ContinuousClock.Instant) async -> Void

@MainActor
protocol AgentServiceProtocol: AnyObject, Observable {
    var connectionState: ConnectionState { get }
    var transcript: [TurnEntry] { get }
    var runState: AgentRunState { get }
    var goal: String { get set }
    var lastError: String? { get set }

    func connect()
    func disconnect()
    func clearTranscript()
    /// Shortens the start of a run that is likely to follow soon.
    func prepareRun()
    func startRun()
    func stopRun()
}

extension AgentServiceProtocol {
    var isConnected: Bool {
        if case .connected = connectionState {
            return true
        }
        return false
    }

    var isRunning: Bool {
        if case .running = runState {
            return true
        }
        return false
    }
}

@MainActor
@Observable
final class AnyAgentService: AgentServiceProtocol {
    private let service: any AgentServiceProtocol

    init(_ service: some AgentServiceProtocol) {
        self.service = service
    }

    var connectionState: ConnectionState {
        service.connectionState
    }

    var transcript: [TurnEntry] {
        service.transcript
    }

    var runState: AgentRunState {
        service.runState
    }

    var goal: String {
        get {
            service.goal
        }
        set {
            service.goal = newValue
        }
    }

    var lastError: String? {
        get {
            service.lastError
        }
        set {
            service.lastError = newValue
        }
    }

    func connect() {
        service.connect()
    }

    func disconnect() {
        service.disconnect()
    }

    func clearTranscript() {
        service.clearTranscript()
    }

    func prepareRun() {
        service.prepareRun()
    }

    func startRun() {
        service.startRun()
    }

    func stopRun() {
        service.stopRun()
    }
}

extension AgentServiceProtocol {
    func eraseToAnyAgentService() -> AnyAgentService {
        AnyAgentService(self)
    }
}

@MainActor
@Observable
final class AgentService: AgentServiceProtocol {
    private struct RemoteModel: Equatable {
        var provider: AgentProvider
        var apiKey: String
        var options: AgentCompletionOptions
    }

    private struct PreparedRun {
        /// An idle connection may be dead without notice, which would delay the
        /// run instead.
        private static let maxAge: Duration = .seconds(60)

        var model: RemoteModel
        var runner: RemoteAgentRunner
        var creation: ContinuousClock.Instant = .now

        func isUsable(for model: RemoteModel) -> Bool {
            self.model == model && creation.duration(to: .now) < Self.maxAge
        }
    }

    var connectionState: ConnectionState = .disconnected
    var transcript: [TurnEntry] = []
    var runState: AgentRunState = .idle
    var lastError: String?

    private var _goal: String = Configuration.lastGoal

    var goal: String {
        get {
            _goal
        }
        set {
            _goal = newValue
            Configuration.lastGoal = newValue
        }
    }

    @ObservationIgnored
    private let captureScreen: ScreenCapture

    @ObservationIgnored
    private let settleScreen: ScreenSettle

    @ObservationIgnored
    private var client: Client?

    @ObservationIgnored
    private var preparedRun: PreparedRun?

    @ObservationIgnored
    private var runTask: Task<Void, Never>?

    @ObservationIgnored
    private var ledBlinker: LEDBlinker?

    @ObservationIgnored
    private var entryCounter: UInt64 = 0

    @ObservationIgnored
    private let liveActivity = LiveActivityManager()

    init(captureScreen: @escaping ScreenCapture, settleScreen: @escaping ScreenSettle) {
        self.captureScreen = captureScreen
        self.settleScreen = settleScreen
    }

    func connect() {
        switch connectionState {
        case .connecting, .connected:
            return
        case .disconnected, .failed:
            break
        }
        connectionState = .connecting
        Task {
            do {
                let client = try Client()
                self.client = client
                connectionState = .connected(deviceName: client.deviceName)
            } catch {
                self.client = nil
                connectionState = .failed(message: "\(error)")
            }
        }
    }

    func disconnect() {
        stopRun()
        client = nil
        connectionState = .disconnected
    }

    func clearTranscript() {
        transcript.removeAll()
    }

    private func nextID() -> UInt64 {
        entryCounter &+= 1
        return entryCounter
    }

    func prepareRun() {
        guard !isRunning, let model = remoteModel(for: Configuration.provider) else {
            return
        }
        if let preparedRun, preparedRun.isUsable(for: model) {
            return
        }
        let runner = Self.runner(for: model)
        preparedRun = PreparedRun(model: model, runner: runner)
        Task {
            await runner.warmUp()
        }
    }

    private func remoteModel(for provider: AgentProvider) -> RemoteModel? {
        let keyName: AgentServiceKeyStore.Name
        var options = AgentCompletionOptions(
            model: "",
            maxTokens: Configuration.agentMaxTokens,
            effort: Configuration.effort.value,
            isFast: Configuration.isFastModeEnabled
        )
        switch provider {
        case .anthropic:
            keyName = .anthropic
            options.model = Configuration.anthropicModel
            options.isFast = options.isFast && Configuration.supportsFastMode(anthropicModel: options.model)
        case .openai:
            keyName = .openai
            options.model = Configuration.openaiModel
        case .foundationModel:
            return nil
        }
        guard let apiKey = try? AgentServiceKeyStore.read(for: keyName), !apiKey.isEmpty else {
            return nil
        }
        return RemoteModel(provider: provider, apiKey: apiKey, options: options)
    }

    private static func runner(for model: RemoteModel) -> RemoteAgentRunner {
        let client: any AgentClient = if model.provider == .openai {
            OpenAIClient(apiKey: model.apiKey)
        } else {
            AnthropicClient(apiKey: model.apiKey)
        }
        let profile = Configuration.promptProfile
        return RemoteAgentRunner(
            client: client,
            system: profile.systemPrompt,
            tools: profile.tools,
            options: model.options,
            maxSteps: Configuration.agentMaxSteps
        )
    }

    func startRun() {
        if case .running = runState {
            return
        }
        guard case .connected = connectionState, let client else {
            lastError = "Not connected."
            return
        }
        let trimmedGoal = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedGoal.isEmpty else {
            lastError = "Goal is empty."
            return
        }

        let provider = Configuration.provider
        let runner: any AgentRunner
        switch provider {
        case .anthropic, .openai:
            guard let model = remoteModel(for: provider) else {
                lastError = "\(provider.displayName) API key is not configured. Open Settings to add one."
                return
            }
            if let preparedRun, preparedRun.isUsable(for: model) {
                runner = preparedRun.runner
            } else {
                runner = Self.runner(for: model)
            }
            preparedRun = nil
        case .foundationModel:
            let profile = Configuration.promptProfile
            runner = LanguageModelAgentRunner(
                system: profile.systemPrompt,
                tools: profile.tools,
                maxSteps: Configuration.agentMaxSteps
            )
        }

        transcript.append(.userGoal(id: nextID(), text: trimmedGoal))
        runState = .running

        Task {
            await NotificationManager.requestAuthorizationIfNeeded()
        }
        liveActivity.start(goal: trimmedGoal)

        let blinker = LEDBlinker(client: client)
        ledBlinker = blinker
        let dispatcher = AgentToolDispatcher(
            client: client,
            captureScreen: captureScreen,
            settleScreen: settleScreen,
            ledBlinker: blinker
        )
        let events = runner.run(goal: trimmedGoal, dispatcher: dispatcher)

        runTask = Task { [weak self] in
            for await event in events {
                self?.handle(event: event)
            }
            self?.runTaskFinished()
        }
    }

    func stopRun() {
        runTask?.cancel()
        runTask = nil
        ledBlinker?.turnOff()
        ledBlinker = nil
        if case .running = runState {
            runState = .idle
            liveActivity.stop()
        }
    }

    private func handle(event: AgentEvent) {
        switch event {
        case .assistantText(let text):
            transcript.append(.assistantText(id: nextID(), text: text))
            liveActivity.update(statusText: "Thinking…", lastUpdate: text)
        case .toolUse(let useId, let name, let input):
            transcript.append(.toolUse(id: nextID(), useId: useId, name: name, input: input))
            liveActivity.update(statusText: name, lastUpdate: nil)
        case .toolResult(let useId, let name, let output):
            transcript.append(
                .toolResult(
                    id: nextID(),
                    useId: useId,
                    name: name,
                    content: output.content,
                    isError: output.isError
                )
            )
            let statusText = output.isError ? "\(name) ✗" : "\(name) →"
            liveActivity.update(statusText: statusText, lastUpdate: output.content)
        case .observation(let output):
            transcript.append(
                .observation(
                    id: nextID(),
                    content: output.content,
                    isError: output.isError,
                    image: output.image.flatMap { UIImage(data: $0.data) }
                )
            )
        case .finished(let reason, let summary, let success):
            transcript.append(
                .finished(
                    id: nextID(),
                    summary: summary,
                    success: success,
                    stopReason: String(describing: reason)
                )
            )
            let successFlag = success ?? true
            runState = .finished(success: successFlag, summary: summary)
            Task {
                await NotificationManager.notifyFinished(success: successFlag, summary: summary)
            }
            liveActivity.finish(success: successFlag, summary: summary)
        case .error(let message):
            transcript.append(.error(id: nextID(), message: message))
            runState = .failed(message: message)
            Task {
                await NotificationManager.notifyError(message: message)
            }
            liveActivity.finish(success: false, summary: message)
        }
    }

    private func runTaskFinished() {
        runTask = nil
        ledBlinker?.turnOff()
        ledBlinker = nil
        if case .running = runState {
            runState = .idle
            Task {
                await NotificationManager.notifyStopped()
            }
            liveActivity.stop()
        }
    }
}

@MainActor
@Observable
final class PreviewAgentService: AgentServiceProtocol {
    var connectionState: ConnectionState
    var transcript: [TurnEntry]
    var runState: AgentRunState
    var goal: String
    var lastError: String?

    init(
        connectionState: ConnectionState = .disconnected,
        transcript: [TurnEntry] = [],
        runState: AgentRunState = .idle,
        goal: String = "",
        lastError: String? = nil
    ) {
        self.connectionState = connectionState
        self.transcript = transcript
        self.runState = runState
        self.goal = goal
        self.lastError = lastError
    }

    func connect() {
    }

    func disconnect() {
    }

    func clearTranscript() {
        transcript.removeAll()
    }

    func prepareRun() {
    }

    func startRun() {
    }

    func stopRun() {
    }

    static var sampleTranscript: [TurnEntry] {
        [
            .userGoal(id: 1, text: "Open Settings and toggle Wi-Fi."),
            .assistantText(id: 2, text: "Opening Settings at (100, 400)."),
            .toolUse(
                id: 3, useId: "tu_1",
                name: "mouse_click",
                input: .object(["x": .int(100), "y": .int(400)])
            ),
            .toolResult(
                id: 4, useId: "tu_1",
                name: "mouse_click",
                content: "clicked left at (100, 400)",
                isError: false
            ),
            .observation(id: 5, content: "image 642×1389", isError: false, image: nil),
            .finished(id: 6, summary: "Toggled Wi-Fi off.", success: true, stopReason: "endTurn"),
        ]
    }
}
