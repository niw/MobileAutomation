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
    case connecting
    case connected(deviceName: String)
    case failed(message: String)
}

enum AgentRunState {
    case idle
    case running
    /// The last run ended with this question. The answer starts another one.
    case waiting(PendingQuestion)
    case finished(success: Bool, summary: String?)
    case failed(message: String)
}

/// What happens in a run, for a voice call.
enum AgentRunUpdate {
    case started(title: String)
    case text(String)
    case action(String)
    case actionFailed(String)
    case asked(PendingQuestion)
    /// The user answered in the app, a notification, the Live Activity or with
    /// the board.
    case answered(question: PendingQuestion, text: String)
    /// The question needs no answer anymore.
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

typealias ScreenCapture = @Sendable () async -> ScreenBitmap?

typealias ScreenSettle = @Sendable (ContinuousClock.Instant) async -> Void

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
    /// Also withdraws a pending question.
    func stopRun()
    /// Returns `false` without doing anything unless the question is pending.
    @discardableResult
    func answer(_ answer: PendingQuestion.Answer, to id: PendingQuestion.ID) -> Bool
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

    var pendingQuestion: PendingQuestion? {
        if case .waiting(let question) = runState {
            return question
        }
        return nil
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

    @discardableResult
    func answer(_ answer: PendingQuestion.Answer, to id: PendingQuestion.ID) -> Bool {
        service.answer(answer, to: id)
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

    /// A question that the board waits for.
    private struct BoardConfirmation {
        var number: Int
        var questionID: PendingQuestion.ID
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
    private let captureScreen: ScreenCapture

    @ObservationIgnored
    private let settleScreen: ScreenSettle

    @ObservationIgnored
    private var client: Client?

    @ObservationIgnored
    private var boardConfirmation: BoardConfirmation?

    /// The last number that was used, so that a late answer matches no other
    /// question.
    @ObservationIgnored
    private var boardConfirmationNumber: Int = 0

    @ObservationIgnored
    private var boardAnswerTask: Task<Void, Never>?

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

    /// Set while the result of a run is spoken.
    @ObservationIgnored
    var isNotificationSilent: Bool = false

    /// What the current run belongs to.
    @ObservationIgnored
    private var currentWork: AgentWork?

    /// What the last run belonged to.
    @ObservationIgnored
    private(set) var previousWork: AgentWork?

    /// Keeps the notification of a question and its removal in order.
    @ObservationIgnored
    private var questionTask: Task<Void, Never>?

    @ObservationIgnored
    private var entryCounter: UInt64 = 0

    @ObservationIgnored
    private let liveActivity: LiveActivityManager

    init(
        captureScreen: @escaping ScreenCapture,
        settleScreen: @escaping ScreenSettle,
        liveActivity: LiveActivityManager
    ) {
        self.captureScreen = captureScreen
        self.settleScreen = settleScreen
        self.liveActivity = liveActivity
        updateAvailability()
    }

    func updateAvailability() {
        let provider = Configuration.provider
        let isKeyMissing = provider != .foundationModel && remoteModel(for: provider) == nil
        missingKeyProvider = isKeyMissing ? provider : nil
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
                // The app may have ended during a question.
                try? client.cancelConfirmation()
                receiveBoardAnswers(from: client)
                connectionState = .connected(deviceName: client.deviceName)
            } catch {
                self.client = nil
                connectionState = .failed(message: "\(error)")
            }
        }
    }

    func disconnect() {
        stopRun()
        boardAnswerTask?.cancel()
        boardAnswerTask = nil
        client = nil
        connectionState = .disconnected
    }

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
        guard case .connected = connectionState, let client else {
            throw AgentRunError(errorDescription: "Not connected.")
        }
        let runner = try makeRunner()
        if let question = pendingQuestion {
            // The Live Activity goes on with this run.
            withdraw(question)
        } else {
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

        let blinker = LEDBlinker(client: client)
        let dispatcher = AgentToolDispatcher(
            client: client,
            captureScreen: captureScreen,
            settleScreen: settleScreen,
            ledBlinker: blinker
        )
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
        if let question = pendingQuestion {
            withdraw(question)
            liveActivity.stop()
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

    // MARK: - Questions

    /// The current work, or else the last one.
    var latestWork: AgentWork? {
        guard var work = currentWork else {
            return previousWork
        }
        work.outcome = "Interrupted by the latest request. The last action may be incomplete."
        return work
    }

    private func ask(_ question: PendingQuestion) {
        // The runner sends nothing after a question.
        activeRun?.ledBlinker.turnOff()
        activeRun = nil
        transcript.append(.question(id: nextID(), text: question.text, choices: question.choices))
        runState = .waiting(question)
        publish(.asked(question))
        let previousTask = questionTask
        questionTask = Task { [isNotificationSilent] in
            await previousTask?.value
            await NotificationManager.notifyQuestion(question, isSilent: isNotificationSilent)
        }
        liveActivity.ask(question)
        requestBoardConfirmation(of: question)
    }

    private func withdraw(_ question: PendingQuestion) {
        runState = .idle
        cancelBoardConfirmation()
        let previousTask = questionTask
        questionTask = Task {
            await previousTask?.value
            NotificationManager.removeQuestion(question)
        }
    }

    @discardableResult
    func answer(_ answer: PendingQuestion.Answer, to id: PendingQuestion.ID) -> Bool {
        guard let question = pendingQuestion,
              question.id == id,
              var work = previousWork,
              let text = question.text(of: answer)
        else {
            return false
        }
        onRunUpdate?(.answered(question: question, text: text))
        if question.isStop(answer) {
            transcript.append(.answer(id: nextID(), text: text))
            stopRun()
            return true
        }
        work.answers.append(AgentWork.Answer(question: question.text, text: text))
        work.outcome = nil
        do {
            try startRun(goal: work.continuedGoal, title: text, continuing: work)
        } catch {
            // The question is still pending, so the user can try again.
            let message = error.localizedDescription
            lastError = message
            Task { [isNotificationSilent] in
                await NotificationManager.notifyError(message: message, isSilent: isNotificationSilent)
            }
            requestBoardConfirmation(of: question)
        }
        return true
    }

    // MARK: - Board

    private func requestBoardConfirmation(of question: PendingQuestion) {
        guard question.isAnswerableOnBoard, let client else {
            return
        }
        let numbers = Client.confirmationNumbers
        boardConfirmationNumber = boardConfirmationNumber < numbers.upperBound
            ? boardConfirmationNumber + 1
            : numbers.lowerBound
        do {
            try client.requestConfirmation(number: boardConfirmationNumber)
            boardConfirmation = BoardConfirmation(number: boardConfirmationNumber, questionID: question.id)
        } catch {
            // The question can still be answered everywhere else.
            boardConfirmation = nil
        }
    }

    private func cancelBoardConfirmation() {
        guard boardConfirmation != nil else {
            return
        }
        boardConfirmation = nil
        try? client?.cancelConfirmation()
    }

    private func receiveBoardAnswers(from client: Client) {
        boardAnswerTask?.cancel()
        let answers = client.confirmationAnswers
        boardAnswerTask = Task { [weak self] in
            for await answer in answers {
                self?.handle(boardAnswer: answer)
            }
        }
    }

    private func handle(boardAnswer: ConfirmationAnswer) {
        guard let confirmation = boardConfirmation, confirmation.number == boardAnswer.number else {
            return
        }
        // The board waits for one answer only.
        boardConfirmation = nil
        answer(.choice(boardAnswer.isAllowed ? 0 : 1), to: confirmation.questionID)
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
        case .asked(let question):
            work.outcome = "Asked the user: \(question.text)"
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
            Task { [isNotificationSilent] in
                await NotificationManager.notifyFinished(
                    success: successFlag,
                    summary: summary,
                    isSilent: isNotificationSilent
                )
            }
            liveActivity.finish(success: successFlag, summary: summary)
        case .question(let question):
            ask(PendingQuestion(question))
        case .stepLimitReached(let limit):
            ask(PendingQuestion(stepLimit: limit))
        case .error(let message):
            transcript.append(.error(id: nextID(), message: message))
            runState = .failed(message: message)
            publish(.failed(message: message))
            Task { [isNotificationSilent] in
                await NotificationManager.notifyError(message: message, isSilent: isNotificationSilent)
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
            Task { [isNotificationSilent] in
                await NotificationManager.notifyStopped(isSilent: isNotificationSilent)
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

    @discardableResult
    func answer(_ answer: PendingQuestion.Answer, to id: PendingQuestion.ID) -> Bool {
        false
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
