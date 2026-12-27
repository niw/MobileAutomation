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

/// What happens in a run, for a voice call.
enum AgentRunUpdate {
    case started(request: String)
    /// The user typed this, which may be the request of the run.
    case typed(String)
    case text(String)
    case action(String)
    case asked(UserRequest)
    /// The user answered in the app, a notification, the Live Activity or with
    /// the board.
    case answered(request: UserRequest, text: String)
    /// The request needs no response anymore.
    case dismissed
    case finished(outcome: String)
    case failed(outcome: String)
    case stopped(outcome: String)
}

struct AgentRunError: LocalizedError {
    var errorDescription: String?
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
        var turnID: ChatTurn.ID
        var inbox: AgentInbox
        var dispatcher: AgentToolDispatcher
        var ledBlinker: LEDBlinker
        /// Set when the model has called `done`.
        var doneInput: JSONValue?
    }

    private(set) var connectionState: ConnectionState = .disconnected
    private(set) var isRunning: Bool = false
    private(set) var missingKeyProvider: AgentProvider?
    var lastError: String?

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

    /// Messages that came while a run was ending. They start the next one.
    @ObservationIgnored
    private var queuedItemIDs: [ChatItem.ID] = []

    @ObservationIgnored
    private var summaryTask: Task<Void, Never>?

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

    @ObservationIgnored
    private let chat: Chat

    @ObservationIgnored
    private let requests: UserRequestCenter

    @ObservationIgnored
    private let boardPresenter: BoardRequestPresenter

    @ObservationIgnored
    private let notificationPresenter = NotificationRequestPresenter()

    @ObservationIgnored
    private let liveActivity: LiveActivityManager

    init(
        chat: Chat,
        screenCapture: ScreenCaptureService,
        requests: UserRequestCenter,
        liveActivity: LiveActivityManager
    ) {
        self.chat = chat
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

    // MARK: - Models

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

    private static func client(for model: RemoteModel) -> any AgentClient {
        if model.provider == .openai {
            OpenAIClient(apiKey: model.apiKey)
        } else {
            AnthropicClient(apiKey: model.apiKey)
        }
    }

    private static func runner(for model: RemoteModel) -> RemoteAgentRunner {
        let profile = Configuration.promptProfile
        return RemoteAgentRunner(
            client: client(for: model),
            system: profile.systemPrompt,
            tools: profile.tools,
            options: model.options,
            maxSteps: Configuration.agentMaxSteps
        )
    }

    // MARK: - Turns

    func send(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return false
        }
        if let request = requests.pending {
            return requests.respond(.text(text), to: request.id)
        }
        if let run = activeRun {
            send(text, to: run)
            return true
        }
        do {
            try startTurn(message: text)
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    private func send(_ text: String, to run: ActiveRun) {
        let message = AgentUserMessage(text: text)
        var item = ChatItem(id: message.id, isPending: true, content: .user(text))
        if run.inbox.append(message) {
            item.turnID = run.turnID
            chat.append(item)
            chat.moveTurnToEnd(run.turnID)
        } else {
            chat.append(item)
            queuedItemIDs.append(item.id)
        }
    }

    private func startQueuedTurn() {
        let ids = queuedItemIDs
        guard !ids.isEmpty else {
            return
        }
        queuedItemIDs = []
        do {
            try startTurn(
                message: ids.compactMap(chat.text(of:)).joined(separator: "\n"),
                origin: .queued(ids)
            )
        } catch {
            for id in ids {
                chat.markAsDelivered(id)
            }
            reportError(error.localizedDescription)
        }
    }

    enum TurnOrigin {
        case typed
        /// The chat already has the message.
        case spoken
        /// The chat already has the messages.
        case queued([ChatItem.ID])
        /// There is no message of the user.
        case setup
    }

    /// Starts a turn in place of the current one, if any. `request` is what
    /// `message` responds to.
    func startTurn(message: String, respondingTo request: UserRequest? = nil, origin: TurnOrigin = .typed) throws {
        let runner = try makeRunner()
        if requests.pending == nil {
            stopRun(outcome: "Interrupted by the latest message. The last action may be incomplete.")
        }
        var isSpoken = false
        var queuedIDs: [ChatItem.ID] = []
        switch origin {
        case .spoken:
            isSpoken = true
        case .queued(let ids):
            queuedIDs = ids
        case .typed, .setup:
            break
        }
        let goal = ChatPrompt(
            message: message,
            request: request,
            isSpoken: isSpoken,
            setup: setupDescription,
            conversation: chat.conversation(maxLength: Configuration.conversationLength, without: queuedIDs),
            previousTurns: chat.latestWork
        )
        .goal

        var turn = ChatTurn(request: message)
        if request != nil {
            turn.continuedTurnID = chat.lastTurn?.id
        }
        // Late speech restarts a turn that has just begun.
        if isSpoken, let lastTurn = chat.lastTurn, lastTurn.state == .stopped, lastTurn.actionCount == 0 {
            chat.discardTurn(lastTurn.id)
            turn.continuedTurnID = lastTurn.continuedTurnID
        }
        turn.entries.append(TurnEntry(content: .message(message)))
        if case .typed = origin {
            chat.append(ChatItem(turnID: turn.id, content: .user(message)))
        }
        for id in queuedIDs {
            chat.markAsDelivered(id, to: turn.id)
        }
        chat.append(turn)
        if isSpoken {
            chat.assignSpeech(to: turn.id)
        }
        isRunning = true
        onRunUpdate?(.started(request: message))
        // `answered` has already reported a response.
        if !isSpoken, request == nil {
            onRunUpdate?(.typed(message))
        }

        Task {
            await NotificationManager.requestAuthorizationIfNeeded()
        }
        liveActivity.start(goal: message)
        // The Live Activity goes on with this run.
        requests.withdraw()

        let blinker = LEDBlinker()
        let dispatcher = AgentToolDispatcher(device: device, ledBlinker: blinker)
        let inbox = AgentInbox()
        runCounter &+= 1
        let id = runCounter
        let closingTask = closingTask
        let task = Task { [weak self] in
            await closingTask?.value
            guard !Task.isCancelled else {
                return
            }
            for await event in runner.run(goal: goal, inbox: inbox, dispatcher: dispatcher) {
                guard let self, activeRun?.id == id else {
                    return
                }
                handle(event)
            }
            self?.runTaskFinished(id: id)
        }
        activeRun = ActiveRun(
            id: id,
            task: task,
            turnID: turn.id,
            inbox: inbox,
            dispatcher: dispatcher,
            ledBlinker: blinker
        )
    }

    private var setupDescription: String {
        """
        Controller: \(client == nil ? "not connected, so that you can't do anything on the device" : "connected")
        Screen capture: \(screenCapture.state == .capturing ? "on" : "off, so that you can't see the screen")
        """
    }

    private var device: AgentDevice {
        AgentDevice(
            controller: { [weak self] in
                self?.client
            },
            isCapturing: { [screenCapture] in
                screenCapture.state == .capturing
            },
            hasJapaneseKeyboard: {
                UITextInputMode.activeInputModes.contains { inputMode in
                    inputMode.primaryLanguage?.hasPrefix("ja") == true
                }
            },
            captureScreen: { [screenCapture] in
                await screenCapture.capture(scale: Self.captureScale)
            },
            settleScreen: { [screenCapture] start in
                await screenCapture.settle(since: start)
            },
            searchChat: { [chat] keywords in
                await chat.search(for: keywords)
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
        if requests.pending != nil {
            requests.withdraw()
            if let turn = chat.lastTurn {
                chat.updateTurn(turn.id) { turn in
                    turn.outcome?.append(" The user did not go on.")
                }
            }
            onRunUpdate?(.dismissed)
            return
        }
        stopRun(outcome: "The user stopped this in the app.")
    }

    private func stopRun(outcome: String) {
        guard let run = activeRun else {
            return
        }
        activeRun = nil
        for id in queuedItemIDs {
            chat.markAsDelivered(id)
        }
        queuedItemIDs = []
        run.task.cancel()
        let previousClosingTask = closingTask
        closingTask = Task {
            await previousClosingTask?.value
            await run.dispatcher.close()
            run.ledBlinker.turnOff()
        }
        isRunning = false
        // The turn may only be waiting for the last screenshot.
        if chat.turn(run.turnID)?.state == .running {
            endTurn(run.turnID, state: .stopped, outcome: outcome)
            onRunUpdate?(.stopped(outcome: outcome))
        }
        liveActivity.stop()
    }

    private func endTurn(_ id: ChatTurn.ID, state: ChatTurn.State, outcome: String) {
        chat.updateTurn(id) { turn in
            turn.state = state
            turn.endDate = .now
            turn.outcome = outcome
        }
        // A run that fails or stops does not take the remaining messages. The
        // next one gets them with the conversation.
        chat.markMessagesAsDelivered(to: id)
    }

    /// Shows the reply, which GPT-Live speaks instead during a call.
    private func finishTurn(_ id: ChatTurn.ID, success: Bool, summary: String?) {
        guard let turn = chat.turn(id), turn.state == .running else {
            return
        }
        let reply = summary.flatMap { $0.isEmpty ? nil : $0 } ??
            turn.lastText ??
            (success ? "Done." : "Not done.")
        endTurn(id, state: success ? .succeeded : .unsuccessful, outcome: reply)
        if !isInCall {
            chat.append(ChatItem(turnID: id, content: .reply(reply)))
        }
        onRunUpdate?(.finished(outcome: reply))
    }

    func reportError(_ message: String) {
        chat.append(ChatItem(content: .error(message)))
    }

    // MARK: - Requests

    var pendingRequest: UserRequest? {
        requests.pending
    }

    private func ask(_ request: UserRequest, for turnID: ChatTurn.ID) {
        // The runner sends nothing after a request.
        activeRun?.ledBlinker.turnOff()
        activeRun = nil
        isRunning = false
        chat.append(.question(text: request.text, choices: request.choices), to: turnID)
        endTurn(turnID, state: .waiting, outcome: "You asked the user: \(request.text)")
        // The card shows the text until there is a response.
        if !isInCall {
            chat.append(ChatItem(id: request.id, turnID: turnID, content: .reply(request.text)))
        }
        onRunUpdate?(.asked(request))
        requests.present(request)
        // The user has not seen the request when writing these.
        startQueuedTurn()
    }

    private func handle(_ response: UserResponse, to request: UserRequest) {
        let text = request.text(of: response)
        if let text {
            onRunUpdate?(.answered(request: request, text: text))
        }
        if request.isStop(response) {
            if let text {
                chat.append(ChatItem(turnID: chat.lastTurn?.id, content: .user(text)))
            }
            stopRun()
            return
        }
        guard let text else {
            return
        }
        do {
            try startTurn(message: text, respondingTo: request, origin: response == .ready ? .setup : .typed)
        } catch {
            // The request is still pending, so the user can try again.
            let message = error.localizedDescription
            lastError = message
            Task { [isInCall] in
                await NotificationManager.notifyError(message: message, isSilent: isInCall)
            }
        }
    }

    // MARK: - Pointer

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

    // MARK: - Events

    private func handle(_ event: AgentEvent) {
        guard let turnID = activeRun?.turnID else {
            return
        }
        switch event {
        case .assistantText(let text):
            chat.append(.assistantText(text), to: turnID)
            onRunUpdate?(.text(text))
            liveActivity.update(statusText: "Thinking…", lastUpdate: text)
        case .toolUse(let id, let name, let input):
            let entry = TurnEntry(content: .toolUse(id: id, name: name, input: input))
            chat.append(entry.content, to: turnID)
            liveActivity.update(statusText: entry.activity ?? name, lastUpdate: nil)
            if name == agentDoneToolName {
                activeRun?.doneInput = input
            } else if entry.isAction {
                onRunUpdate?(.action("\(name) \(input.compactDescription)"))
            }
        case .toolResult(let id, let name, let output):
            chat.append(
                .toolResult(id: id, name: name, content: output.content, isError: output.isError),
                to: turnID
            )
            if name == agentDoneToolName, !output.isError, let doneInput = activeRun?.doneInput {
                // The runner still takes a last screenshot before it finishes.
                // The reply does not have to wait for that.
                finishTurn(
                    turnID,
                    success: doneInput["success"]?.boolValue ?? true,
                    summary: doneInput["summary"]?.stringValue
                )
            }
        case .observation(let output):
            let image = output.image.flatMap { UIImage(data: $0.data) }
            chat.append(
                .observation(content: output.content, isError: output.isError, hasImage: image != nil),
                image: image,
                to: turnID
            )
        case .userMessage(let message):
            chat.markAsDelivered(message.id)
            chat.append(.message(message.text), to: turnID)
            onRunUpdate?(.typed(message.text))
        case .finished(let reason, let summary, let success):
            let success = success ?? true
            finishTurn(turnID, success: success, summary: summary)
            chat.append(
                .finished(summary: summary, success: success, stopReason: String(describing: reason)),
                to: turnID
            )
            isRunning = false
            let reply = chat.turn(turnID)?.outcome
            Task { [isInCall] in
                await NotificationManager.notifyFinished(success: success, summary: reply, isSilent: isInCall)
            }
            liveActivity.finish(success: success, summary: reply)
        case .question(let question):
            ask(UserRequest(question), for: turnID)
        case .stepLimitReached(let limit):
            ask(UserRequest(stepLimit: limit), for: turnID)
        case .endedByTool(_, let input):
            guard let request = UserRequest(setupInput: input) else {
                return
            }
            ask(request, for: turnID)
        case .error(let message):
            isRunning = false
            chat.append(.error(message), to: turnID)
            let outcome = "The request failed. \(message)"
            endTurn(turnID, state: .failed, outcome: outcome)
            chat.append(ChatItem(turnID: turnID, content: .error(message)))
            onRunUpdate?(.failed(outcome: outcome))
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
        if isRunning {
            isRunning = false
            let outcome = "The work ended without a result."
            endTurn(run.turnID, state: .stopped, outcome: outcome)
            onRunUpdate?(.stopped(outcome: outcome))
            Task { [isInCall] in
                await NotificationManager.notifyStopped(isSilent: isInCall)
            }
            liveActivity.stop()
        }
        startQueuedTurn()
        updateSummary()
    }

    // MARK: - Chat

    func delete(_ item: ChatItem) {
        chat.delete(item)
        updateSummary()
    }

    func deleteChat() {
        stopRun()
        // This also stops a run that has already answered.
        stopRun(outcome: "")
        chat.deleteAll()
    }

    /// Folds the older half of the messages into the summary if there are too
    /// many of them.
    private func updateSummary() {
        guard summaryTask == nil, let summarizer = makeSummarizer() else {
            return
        }
        summaryTask = Task {
            // The user may delete a message meanwhile.
            while await !updateSummary(with: summarizer) {
            }
            summaryTask = nil
        }
    }

    /// Returns `false` if the messages have changed, and this has to start over.
    private func updateSummary(with summarizer: ChatSummarizer) async -> Bool {
        let maxLength = Configuration.conversationLength
        let generation = chat.generation
        let messages = await chat.messagesWithoutSummary()
        let lengths = messages.map { ChatPrompt.line(for: $0)?.count ?? 0 }
        guard lengths.reduce(0, +) > maxLength else {
            return true
        }
        var recentCount = 0
        var recentLength = 0
        for length in lengths.reversed() {
            recentLength += length
            guard recentLength <= maxLength / 2 else {
                break
            }
            recentCount += 1
        }
        for chunk in summarizer.chunks(of: messages.dropLast(recentCount)) {
            var memory = chat.memory
            // The next turn tries again after a failure.
            guard let summary = try? await summarizer.summary(of: chunk, after: memory.summary) else {
                return true
            }
            memory.summary = summary
            memory.summarizedUntil = chunk.last?.date
            guard chat.updateMemory(memory, generation: generation) else {
                return false
            }
        }
        return true
    }

    private func makeSummarizer() -> ChatSummarizer? {
        let provider = Configuration.provider
        guard provider != .foundationModel else {
            return .onDevice
        }
        guard let model = remoteModel(for: provider) else {
            return nil
        }
        var options = model.options
        options.isFast = false
        return ChatSummarizer(client: Self.client(for: model), options: options)
    }
}
