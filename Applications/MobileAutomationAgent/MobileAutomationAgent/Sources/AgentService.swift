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
import VoiceSupport

enum ConnectionState {
    case disconnected
    case connected(deviceName: String)
    case failed(message: String)
}

enum AgentRunState {
    case idle
    case running
    /// The last run ended with this request. The response starts another one.
    case waiting(UserRequest)
    case finished(success: Bool, summary: String?)
    case failed(message: String)
}

/// What happens in a run, for a voice call.
enum AgentRunUpdate {
    case started(title: String)
    case text(String)
    case action(String)
    case actionFailed(String)
    case asked(UserRequest)
    /// The user answered in the app, a notification, the Live Activity or with
    /// the board.
    case answered(request: UserRequest, text: String)
    /// The request needs no response anymore.
    case dismissed
    case finished(success: Bool, summary: String?)
    case failed(message: String)
    case stopped
}

struct AgentRunError: LocalizedError {
    var errorDescription: String?
}

enum TurnEntry: Identifiable {
    case speech(id: UInt64, speaker: LiveSpeaker, text: String)
    case userGoal(id: UInt64, text: String)
    case assistantText(id: UInt64, text: String)
    case toolUse(id: UInt64, useId: String, name: String, input: JSONValue)
    case toolResult(id: UInt64, useId: String, name: String, content: String, isError: Bool)
    case observation(id: UInt64, content: String, isError: Bool, image: UIImage?)
    case question(id: UInt64, text: String, choices: [String])
    case answer(id: UInt64, text: String)
    case finished(id: UInt64, summary: String?, success: Bool?, stopReason: String)
    case error(id: UInt64, message: String)

    var id: UInt64 {
        switch self {
        case .speech(let id, _, _),
             .userGoal(let id, _),
             .assistantText(let id, _),
             .toolUse(let id, _, _, _),
             .toolResult(let id, _, _, _, _),
             .observation(let id, _, _, _),
             .question(let id, _, _),
             .answer(let id, _),
             .finished(let id, _, _, _),
             .error(let id, _):
            id
        }
    }
}

@MainActor
protocol AgentServiceProtocol: AnyObject, Observable {
    var connectionState: ConnectionState { get }
    var transcript: [TurnEntry] { get }
    var runState: AgentRunState { get }
    var goal: String { get set }
    /// The selected provider, if it needs an API key that is not stored.
    var missingKeyProvider: AgentProvider? { get }
    var lastError: String? { get set }

    /// Call this when the settings may have changed.
    func updateAvailability()
    func connect()
    func disconnect()
    func clearTranscript()
    /// Shortens the start of a run that is likely to follow soon.
    func prepareRun()
    func startRun()
    /// Also withdraws a pending request.
    func stopRun()
    /// Clicks while no run is in progress. `position` is from 0 to 1 on each
    /// axis of the screen.
    func click(at position: CGPoint) async throws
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

    var missingKeyProvider: AgentProvider? {
        service.missingKeyProvider
    }

    func updateAvailability() {
        service.updateAvailability()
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

    func click(at position: CGPoint) async throws {
        try await service.click(at: position)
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

    private struct ActiveRun {
        var id: UInt64
        var task: Task<Void, Never>
        var dispatcher: AgentToolDispatcher
        var ledBlinker: LEDBlinker
        var doneInput: JSONValue?
    }

    var connectionState: ConnectionState = .disconnected
    var transcript: [TurnEntry] = []
    var runState: AgentRunState = .idle
    private(set) var missingKeyProvider: AgentProvider?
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
    private let screenCapture: ScreenCaptureService

    /// Downscale factor applied to every screenshot the agent sees.
    private static let captureScale: CGFloat = 0.5

    /// Lets all parts of a controller appear that was just plugged in.
    private static let setupChangeDelay: Duration = .milliseconds(300)

    @ObservationIgnored
    private var client: Client?

    /// Whether to connect as soon as there is a controller.
    @ObservationIgnored
    private var connectsAutomatically: Bool = true

    @ObservationIgnored
    private var setupChangeTask: Task<Void, Never>?

    @ObservationIgnored
    private var preparedRun: PreparedRun?

    @ObservationIgnored
    private var activeRun: ActiveRun?

    /// Completes when stopped runs send no more input.
    @ObservationIgnored
    private var closingTask: Task<Void, Never>?

    @ObservationIgnored
    private var runCounter: UInt64 = 0

    @ObservationIgnored
    var onRunUpdate: ((AgentRunUpdate) -> Void)?

    /// Set while results and requests are spoken.
    @ObservationIgnored
    var isInCall: Bool = false {
        didSet {
            notificationPresenter.isSilent = isInCall
        }
    }

    /// What the current run belongs to.
    @ObservationIgnored
    private var currentWork: AgentWork?

    /// What the last run belonged to.
    @ObservationIgnored
    private(set) var previousWork: AgentWork?

    @ObservationIgnored
    private var entryCounter: UInt64 = 0

    @ObservationIgnored
    private let requests: UserRequestCenter

    @ObservationIgnored
    private let boardPresenter: BoardRequestPresenter

    @ObservationIgnored
    private let notificationPresenter = NotificationRequestPresenter()

    @ObservationIgnored
    private let liveActivity: LiveActivityManager

    init(
        screenCapture: ScreenCaptureService,
        requests: UserRequestCenter,
        liveActivity: LiveActivityManager
    ) {
        self.screenCapture = screenCapture
        self.requests = requests
        self.liveActivity = liveActivity
        boardPresenter = BoardRequestPresenter(center: requests)
        requests.add(boardPresenter)
        requests.add(notificationPresenter)
        requests.add(liveActivity)
        updateAvailability()
        requests.onResponse = { [weak self] request, response in
            self?.handle(response, to: request)
        }
    }

    func updateAvailability() {
        let provider = Configuration.provider
        let isKeyMissing = provider != .foundationModel && remoteModel(for: provider) == nil
        missingKeyProvider = isKeyMissing ? provider : nil
    }

    // MARK: - Controller

    /// Connects whenever a controller is there, until the user disconnects.
    func startConnectingAutomatically() {
        guard setupChangeTask == nil, let changes = try? Client.setupChanges() else {
            return
        }
        updateConnection()
        setupChangeTask = Task { [weak self] in
            for await _ in changes {
                try? await Task.sleep(for: Self.setupChangeDelay)
                self?.updateConnection()
            }
        }
    }

    private func updateConnection() {
        if let client, !client.isAvailable {
            // A run goes on, and the model gets an error for its next input.
            setClient(nil)
        }
        if client == nil, connectsAutomatically, let client = try? Client() {
            setClient(client)
        }
    }

    func connect() {
        guard client == nil else {
            return
        }
        connectsAutomatically = true
        do {
            try setClient(Client())
        } catch {
            connectionState = .failed(message: Self.message(for: error))
        }
    }

    func disconnect() {
        connectsAutomatically = false
        stopRun()
        setClient(nil)
    }

    private func setClient(_ client: Client?) {
        self.client = client
        boardPresenter.client = client
        connectionState = client.map { .connected(deviceName: $0.deviceName) } ?? .disconnected
    }

    private static func message(for error: any Error) -> String {
        switch error {
        case ClientError.destinationNotFound, ClientError.sourceNotFound:
            "Not found. Connect the controller to this device with USB."
        default:
            "\(error)"
        }
    }

    // MARK: -

    func clearTranscript() {
        transcript.removeAll()
    }

    /// Adds speech of a voice call, or replaces the text of an earlier entry.
    /// Returns the ID of the entry.
    func updateSpeech(id: UInt64?, speaker: LiveSpeaker, text: String) -> UInt64 {
        if let id, let index = transcript.lastIndex(where: { $0.id == id }) {
            transcript[index] = .speech(id: id, speaker: speaker, text: text)
            return id
        }
        let id = nextID()
        transcript.append(.speech(id: id, speaker: speaker, text: text))
        return id
    }

    func reportError(_ message: String) {
        transcript.append(.error(id: nextID(), message: message))
    }

    private func nextID() -> UInt64 {
        entryCounter &+= 1
        return entryCounter
    }

    func prepareRun() {
        guard let model = remoteModel(for: Configuration.provider) else {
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
        guard !isRunning else {
            return
        }
        let trimmedGoal = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedGoal.isEmpty else {
            lastError = "Goal is empty."
            return
        }
        do {
            try startRun(goal: trimmedGoal, title: trimmedGoal)
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Starts a run in place of the current one, if any. `title` is what the
    /// user sees as the goal. `work` is what this run continues, if anything.
    func startRun(goal: String, title: String, continuing work: AgentWork? = nil) throws {
        let runner = try makeRunner()
        if pendingRequest == nil {
            stopRun()
        }

        var work = work ?? AgentWork(request: title, goal: goal)
        work.lastText = nil
        work.outcome = nil
        currentWork = work
        transcript.append(
            work.answers.isEmpty ? .userGoal(id: nextID(), text: title) : .answer(id: nextID(), text: title)
        )
        runState = .running
        onRunUpdate?(.started(title: title))

        Task {
            await NotificationManager.requestAuthorizationIfNeeded()
        }
        liveActivity.start(goal: work.request)
        // The Live Activity goes on with this run.
        requests.withdraw()

        let blinker = LEDBlinker()
        let dispatcher = AgentToolDispatcher(device: device, ledBlinker: blinker)
        runCounter &+= 1
        let id = runCounter
        let closingTask = closingTask
        let task = Task { [weak self] in
            await closingTask?.value
            guard !Task.isCancelled else {
                return
            }
            for await event in runner.run(goal: goal, dispatcher: dispatcher) {
                guard let self, activeRun?.id == id else {
                    return
                }
                handle(event: event)
            }
            self?.runTaskFinished(id: id)
        }
        activeRun = ActiveRun(id: id, task: task, dispatcher: dispatcher, ledBlinker: blinker)
    }

    private var device: AgentDevice {
        AgentDevice(
            controller: { [weak self] in
                self?.client
            },
            isCapturing: { [screenCapture] in
                screenCapture.state == .capturing
            },
            captureScreen: { [screenCapture] in
                await screenCapture.capture(scale: Self.captureScale)
            },
            settleScreen: { [screenCapture] start in
                await screenCapture.settle(since: start)
            }
        )
    }

    private func makeRunner() throws -> any AgentRunner {
        let provider = Configuration.provider
        switch provider {
        case .anthropic, .openai:
            guard let model = remoteModel(for: provider) else {
                throw AgentRunError(
                    errorDescription: "\(provider.displayName) API key is not configured. Open Settings to add one."
                )
            }
            defer {
                preparedRun = nil
            }
            guard let preparedRun, preparedRun.isUsable(for: model) else {
                return Self.runner(for: model)
            }
            var runner = preparedRun.runner
            // This may have changed since then.
            runner.maxSteps = Configuration.agentMaxSteps
            return runner
        case .foundationModel:
            let profile = Configuration.promptProfile
            return LanguageModelAgentRunner(
                system: profile.systemPrompt,
                tools: profile.tools,
                maxSteps: Configuration.agentMaxSteps
            )
        }
    }

    func stopRun() {
        if pendingRequest != nil {
            runState = .idle
            requests.withdraw()
            previousWork?.outcome?.append(" The user did not go on.")
            onRunUpdate?(.dismissed)
            return
        }
        guard let run = activeRun else {
            return
        }
        activeRun = nil
        run.task.cancel()
        let previousClosingTask = closingTask
        closingTask = Task {
            await previousClosingTask?.value
            await run.dispatcher.close()
            run.ledBlinker.turnOff()
        }
        if case .running = runState {
            runState = .idle
            liveActivity.stop()
            publish(.stopped)
        }
    }

    // MARK: - Requests

    var pendingRequest: UserRequest? {
        requests.pending
    }

    /// The current work, or else the last one.
    var latestWork: AgentWork? {
        guard var work = currentWork else {
            return previousWork
        }
        work.outcome = "Interrupted by the latest request. The last action may be incomplete."
        return work
    }

    private func ask(_ request: UserRequest) {
        // The runner sends nothing after a request.
        activeRun?.ledBlinker.turnOff()
        activeRun = nil
        transcript.append(.question(id: nextID(), text: request.text, choices: request.choices))
        runState = .waiting(request)
        publish(.asked(request))
        requests.present(request)
    }

    private func handle(_ response: UserResponse, to request: UserRequest) {
        if let text = request.text(of: response) {
            onRunUpdate?(.answered(request: request, text: text))
        }
        if request.isStop(response) {
            if let text = request.text(of: response) {
                transcript.append(.answer(id: nextID(), text: text))
            }
            stopRun()
            return
        }
        guard var work = previousWork, let text = request.text(of: response) else {
            return
        }
        work.answers.append(AgentWork.Answer(question: request.text, text: text))
        work.outcome = nil
        do {
            try startRun(goal: work.continuedGoal, title: text, continuing: work)
        } catch {
            // The request is still pending, so the user can try again.
            let message = error.localizedDescription
            lastError = message
            Task { [isInCall] in
                await NotificationManager.notifyError(message: message, isSilent: isInCall)
            }
        }
    }

    private func publish(_ update: AgentRunUpdate) {
        updateWork(with: update)
        onRunUpdate?(update)
    }

    private func updateWork(with update: AgentRunUpdate) {
        guard var work = currentWork else {
            return
        }
        switch update {
        case .started, .answered, .dismissed:
            return
        case .text(let text):
            work.lastText = text
        case .action(let action):
            work.actions.append(action)
        case .actionFailed(let message):
            if let index = work.actions.indices.last {
                work.actions[index] += " (failed: \(message))"
            }
        case .asked(let request):
            work.outcome = "Asked the user: \(request.text)"
        case .finished(let success, let summary):
            let result = summary.flatMap { $0.isEmpty ? nil : $0 } ?? work.lastText
            work.outcome = result ?? (success ? "Done." : "Not done.")
        case .failed(let message):
            work.outcome = "The request failed. \(message)"
        case .stopped:
            work.outcome = "The user stopped this in the app."
        }
        if work.outcome == nil {
            currentWork = work
        } else {
            currentWork = nil
            previousWork = work
        }
    }

    func click(at position: CGPoint) async throws {
        await closingTask?.value
        try Task.checkCancellation()
        guard case .connected = connectionState, let client else {
            throw AgentRunError(errorDescription: "Not connected.")
        }
        guard !isRunning else {
            throw AgentRunError(errorDescription: "The agent is running.")
        }
        let maxValue = Double(absoluteMouseLogicalMax)
        try client.moveAbsoluteMouse(
            x: Int((position.x * maxValue).rounded()),
            y: Int((position.y * maxValue).rounded())
        )
        try await Task.sleep(for: AgentToolDispatcher.pointerMoveDelay)
        try client.absoluteMouseButton(.left, pressed: true)
        // Always releases, so that a cancelled click leaves no button down.
        try? await Task.sleep(for: AgentToolDispatcher.keyHoldDelay)
        try client.absoluteMouseButton(.left, pressed: false)
    }

    private func handle(event: AgentEvent) {
        switch event {
        case .assistantText(let text):
            transcript.append(.assistantText(id: nextID(), text: text))
            publish(.text(text))
            liveActivity.update(statusText: "Thinking…", lastUpdate: text)
        case .toolUse(let useId, let name, let input):
            transcript.append(.toolUse(id: nextID(), useId: useId, name: name, input: input))
            liveActivity.update(statusText: name, lastUpdate: nil)
            if name == agentDoneToolName {
                activeRun?.doneInput = input
            } else if name != agentAskToolName {
                publish(.action("\(name) \(TranscriptRow.compactJSON(input))"))
            }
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
            if name == agentAskToolName {
                break
            } else if name != agentDoneToolName {
                if output.isError {
                    publish(.actionFailed(output.content))
                }
            } else if !output.isError, let doneInput = activeRun?.doneInput {
                // The runner still takes a last screenshot before it finishes.
                // The spoken result does not have to wait for that.
                publish(
                    .finished(
                        success: doneInput["success"]?.boolValue ?? true,
                        summary: doneInput["summary"]?.stringValue
                    )
                )
            }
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
            publish(.finished(success: successFlag, summary: summary))
            Task { [isInCall] in
                await NotificationManager.notifyFinished(
                    success: successFlag,
                    summary: summary,
                    isSilent: isInCall
                )
            }
            liveActivity.finish(success: successFlag, summary: summary)
        case .question(let question):
            ask(UserRequest(question))
        case .stepLimitReached(let limit):
            ask(UserRequest(stepLimit: limit))
        case .error(let message):
            transcript.append(.error(id: nextID(), message: message))
            runState = .failed(message: message)
            publish(.failed(message: message))
            Task { [isInCall] in
                await NotificationManager.notifyError(message: message, isSilent: isInCall)
            }
            liveActivity.finish(success: false, summary: message)
        }
    }

    private func runTaskFinished(id: UInt64) {
        guard let run = activeRun, run.id == id else {
            return
        }
        activeRun = nil
        run.ledBlinker.turnOff()
        if case .running = runState {
            runState = .idle
            publish(.stopped)
            Task { [isInCall] in
                await NotificationManager.notifyStopped(isSilent: isInCall)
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
    var missingKeyProvider: AgentProvider?
    var lastError: String?

    init(
        connectionState: ConnectionState = .disconnected,
        transcript: [TurnEntry] = [],
        runState: AgentRunState = .idle,
        goal: String = "",
        missingKeyProvider: AgentProvider? = nil,
        lastError: String? = nil
    ) {
        self.connectionState = connectionState
        self.transcript = transcript
        self.runState = runState
        self.goal = goal
        self.missingKeyProvider = missingKeyProvider
        self.lastError = lastError
    }

    func updateAvailability() {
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

    func click(at position: CGPoint) async throws {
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
