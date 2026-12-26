//
//  VoiceCallService.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import AVFAudio
import Foundation
import Observation
import UIKit
import VoiceSupport

enum VoiceCallState {
    case idle
    case connecting
    case active
    case ending
}

@MainActor
protocol VoiceCallServiceProtocol: AnyObject, Observable {
    var state: VoiceCallState { get }
    /// Whether voice calls are turned on and an OpenAI API key is stored.
    var isAvailable: Bool { get }
    /// When the current call started.
    var startDate: Date? { get }
    /// What the user said last in the current call.
    var lastSpeech: String? { get }
    var lastError: String? { get set }

    /// Call this when the settings may have changed.
    func updateAvailability()
    func start()
    func hangUp()
}

@MainActor
@Observable
final class AnyVoiceCallService: VoiceCallServiceProtocol {
    private let service: any VoiceCallServiceProtocol

    init(_ service: some VoiceCallServiceProtocol) {
        self.service = service
    }

    var state: VoiceCallState {
        service.state
    }

    var isAvailable: Bool {
        service.isAvailable
    }

    var startDate: Date? {
        service.startDate
    }

    var lastSpeech: String? {
        service.lastSpeech
    }

    var lastError: String? {
        get {
            service.lastError
        }
        set {
            service.lastError = newValue
        }
    }

    func updateAvailability() {
        service.updateAvailability()
    }

    func start() {
        service.start()
    }

    func hangUp() {
        service.hangUp()
    }
}

extension VoiceCallServiceProtocol {
    func eraseToAnyVoiceCallService() -> AnyVoiceCallService {
        AnyVoiceCallService(self)
    }
}

/// Connects GPT-Live, which only listens and speaks, with the agent, which
/// carries out what GPT-Live delegates.
@MainActor
@Observable
final class VoiceCallService: VoiceCallServiceProtocol {
    private struct Delegation {
        var id: String
        var offset: Double
        /// Empty until any speech of the request has arrived.
        var request: String = ""
        /// Whether the request answers a question of the agent.
        var isAnswer: Bool = false
    }

    /// The run in progress.
    private struct CurrentRun {
        /// `nil` for a run that was not started by voice.
        var delegationID: String?
        var request: String
    }

    private static let model = "gpt-live-1.2"
    private static let maxConversationLength = 4000
    /// The API accepts 500 tokens. A token is at least about 3 bytes in
    /// Japanese, and more in English.
    private static let maxUpdateSize = 1200
    private static let progressInterval: Duration = .seconds(5)
    /// How long to wait for the transcript of a request that has none yet.
    private static let missingSpeechDelay: Duration = .milliseconds(1500)
    /// Collects the rest of a late transcript before it replaces a request.
    private static let lateSpeechDelay: Duration = .milliseconds(200)
    private static let maxIdleDuration: Duration = .seconds(180)
    private static let idleCheckInterval: Duration = .seconds(10)

    private(set) var state: VoiceCallState = .idle {
        didSet {
            agentService.isNotificationSilent = state == .active
            switch state {
            case .connecting:
                liveActivity.startCall()
            case .active:
                liveActivity.callDidConnect(at: startDate ?? .now)
            case .ending:
                break
            case .idle:
                startDate = nil
                lastSpeech = nil
                liveActivity.endCall()
            }
            onCallChange(state != .idle)
        }
    }

    private(set) var isAvailable: Bool = false
    private(set) var startDate: Date?
    private(set) var lastSpeech: String?
    var lastError: String?

    @ObservationIgnored
    private let agentService: AgentService

    @ObservationIgnored
    private let liveActivity: LiveActivityManager

    /// Receives whether a call uses the audio session.
    @ObservationIgnored
    private let onCallChange: (Bool) -> Void

    @ObservationIgnored
    private var session: LiveSession?

    @ObservationIgnored
    private var callTask: Task<Void, Never>?

    @ObservationIgnored
    private var idleTask: Task<Void, Never>?

    @ObservationIgnored
    private var speechTask: Task<Void, Never>?

    @ObservationIgnored
    private var sendTask: Task<Void, Never>?

    @ObservationIgnored
    private var transcript = LiveTranscript()

    /// Transcript entries of the utterances of this call.
    @ObservationIgnored
    private var entryIDs: [LiveTranscript.Utterance.ID: UInt64] = [:]

    @ObservationIgnored
    private var delegation: Delegation?

    @ObservationIgnored
    private var currentRun: CurrentRun?

    @ObservationIgnored
    private var lastActivityTime: ContinuousClock.Instant = .now

    @ObservationIgnored
    private var lastProgressTime: ContinuousClock.Instant?

    init(
        agentService: AgentService,
        liveActivity: LiveActivityManager,
        onCallChange: @escaping (Bool) -> Void
    ) {
        self.agentService = agentService
        self.liveActivity = liveActivity
        self.onCallChange = onCallChange
        updateAvailability()
        agentService.onRunUpdate = { [weak self] update in
            self?.handle(update)
        }
    }

    private var apiKey: String? {
        guard let apiKey = try? AgentServiceKeyStore.read(for: .openai), !apiKey.isEmpty else {
            return nil
        }
        return apiKey
    }

    func updateAvailability() {
        isAvailable = Configuration.isVoiceCallEnabled && apiKey != nil
    }

    // MARK: - Call

    func start() {
        guard state == .idle else {
            return
        }
        guard let apiKey else {
            lastError = "OpenAI API key is not configured. Open Settings to add one."
            return
        }
        state = .connecting
        agentService.prepareRun()
        callTask = Task {
            let isPermitted = await AVAudioApplication.requestRecordPermission()
            // The call was hung up while the permission alert was shown.
            guard !Task.isCancelled else {
                return
            }
            if isPermitted {
                await run(LiveSession(
                    apiKey: apiKey,
                    model: Self.model,
                    instructions: VoicePrompt.instructions
                ))
            } else {
                lastError = "The microphone is not allowed. Open Settings → Apps → Mobile Automation Agent and turn on Microphone."
            }
            callTask = nil
            state = .idle
        }
    }

    func hangUp() {
        switch state {
        case .idle, .ending:
            return
        case .connecting, .active:
            break
        }
        guard let session else {
            callTask?.cancel()
            callTask = nil
            state = .idle
            return
        }
        state = .ending
        speechTask?.cancel()
        Task {
            await session.close()
        }
    }

    private func run(_ session: LiveSession) async {
        self.session = session
        transcript = LiveTranscript()
        entryIDs = [:]
        delegation = nil
        // The IDs of an earlier call are unknown in this one.
        currentRun?.delegationID = nil
        Task {
            await session.connect()
        }
        do {
            for try await event in session.events {
                handle(event)
            }
        } catch {
            fail(with: error)
        }
        idleTask?.cancel()
        speechTask?.cancel()
        self.session = nil
    }

    private func fail(with error: any Error) {
        let message = error.localizedDescription
        lastError = message
        agentService.reportError(message)
        if UIApplication.shared.applicationState == .background {
            Task {
                await NotificationManager.notifyCallEnded(message: message)
            }
        }
    }

    /// Silence is billed like speech, and a call in the background is easy to
    /// forget.
    private func hangUpWhenIdle() {
        lastActivityTime = .now
        idleTask?.cancel()
        idleTask = Task {
            while true {
                try? await Task.sleep(for: Self.idleCheckInterval)
                guard !Task.isCancelled else {
                    return
                }
                if currentRun != nil {
                    lastActivityTime = .now
                } else if lastActivityTime.duration(to: .now) >= Self.maxIdleDuration {
                    hangUp()
                    return
                }
            }
        }
    }

    private func handle(_ event: LiveServerEvent) {
        // No request may start after the user has hung up.
        guard state != .ending else {
            return
        }
        switch event {
        case .started:
            startDate = .now
            state = .active
            hangUpWhenIdle()
            if let currentRun {
                think("The backend is already working on this request: \(currentRun.request)")
            } else if let question = agentService.pendingQuestion {
                think("The backend waits for the user's answer. Delegate it when you hear it. \(Self.describe(question))")
            }
        case .transcript(let fragment):
            handle(fragment)
        case .delegation(let id, let offset):
            handleDelegation(id: id, offset: offset)
        case .error(_, let message):
            // The call goes on after an error that does not close the session.
            agentService.reportError("Voice call: \(message)")
        case .closed, .other:
            break
        }
    }

    // MARK: - Requests

    private func handle(_ fragment: LiveTranscriptFragment) {
        lastActivityTime = .now
        let utterance = transcript.append(fragment)
        let isNewUtterance = entryIDs[utterance.id] == nil
        entryIDs[utterance.id] = agentService.updateSpeech(
            id: entryIDs[utterance.id],
            speaker: utterance.speaker,
            text: utterance.text
        )
        guard fragment.speaker == .user else {
            return
        }
        lastSpeech = utterance.text
        if isNewUtterance {
            // The user is likely about to ask for something.
            agentService.prepareRun()
        }

        // This speech belongs to a request that has been delegated already.
        if let delegation, fragment.start <= delegation.offset,
           delegation.request.isEmpty || currentRun?.delegationID == delegation.id
        {
            speechTask?.cancel()
            speechTask = Task {
                try? await Task.sleep(for: Self.lateSpeechDelay)
                if !Task.isCancelled {
                    startDelegatedRun()
                }
            }
        }
    }

    private func handleDelegation(id: String, offset: Double) {
        lastActivityTime = .now
        speechTask?.cancel()
        delegation = Delegation(id: id, offset: offset)
        if startDelegatedRun() {
            return
        }
        speechTask = Task {
            try? await Task.sleep(for: Self.missingSpeechDelay)
            guard !Task.isCancelled else {
                return
            }
            if let currentRun {
                think("The backend is still working on this request: \(currentRun.request)", for: id)
            } else {
                say(VoicePrompt.missedRequest, for: id)
            }
        }
    }

    /// Starts or restarts the run for the latest delegation. Returns whether
    /// there was any new speech for it.
    @discardableResult
    private func startDelegatedRun() -> Bool {
        guard var delegation, let speech = transcript.takeRequest(until: delegation.offset) else {
            return false
        }
        delegation.request = [delegation.request, speech]
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        // This may turn out to be a new request instead of an answer. The goal
        // has everything that the model needs to tell.
        var work = agentService.latestWork
        if delegation.isAnswer, let index = work?.answers.indices.last {
            work?.answers[index].text = delegation.request
        } else if let question = agentService.pendingQuestion {
            work?.answers.append(AgentWork.Answer(question: question.text, text: delegation.request))
            delegation.isAnswer = true
        }
        self.delegation = delegation

        if let run = currentRun {
            if let oldID = run.delegationID, oldID != delegation.id {
                think("Stopped, because the user made a newer request.", for: oldID)
            }
            // The end of this run is not news to anyone.
            currentRun = nil
        }
        let goal = VoicePrompt.goal(
            request: delegation.request,
            conversation: transcript.conversation(maxLength: Self.maxConversationLength),
            previousWork: work
        )
        work?.goal = goal
        do {
            try agentService.startRun(
                goal: goal,
                title: delegation.request,
                continuing: delegation.isAnswer ? work : nil
            )
            currentRun?.delegationID = delegation.id
        } catch {
            agentService.stopRun()
            say("The request could not start. \(error.localizedDescription)", for: delegation.id)
        }
        return true
    }

    // MARK: - Runs

    private func handle(_ update: AgentRunUpdate) {
        switch update {
        case .started(let title):
            currentRun = CurrentRun(request: title)
            lastProgressTime = nil
        case .text(let text), .action(let text):
            reportProgress(text)
        case .actionFailed:
            break
        case .asked(let question):
            finishRun(outcome: Self.describe(question))
        case .answered(let question, let text):
            lastActivityTime = .now
            think("The user already answered this on the screen. Do not ask again. \(Self.describe(question)) Answer: \(text)")
        case .dismissed:
            think("The question needs no answer anymore. Do not ask it again.")
        case .finished, .failed:
            finishRun(outcome: agentService.previousWork?.outcome)
        case .stopped:
            finishRun(outcome: agentService.previousWork?.outcome, isSpoken: false)
        }
    }

    private static func describe(_ question: PendingQuestion) -> String {
        var text = "Question for the user: \(question.text)"
        if !question.choices.isEmpty {
            text += " Choices: \(question.choices.joined(separator: " / "))."
        }
        return text
    }

    private func finishRun(outcome: String?, isSpoken: Bool = true) {
        guard let run = currentRun, let outcome else {
            return
        }
        currentRun = nil
        lastActivityTime = .now
        if isSpoken {
            say(outcome, for: run.delegationID)
        } else {
            think(outcome, for: run.delegationID)
        }
    }

    private func reportProgress(_ text: String) {
        guard let currentRun else {
            return
        }
        if let lastProgressTime, lastProgressTime.duration(to: .now) < Self.progressInterval {
            return
        }
        lastProgressTime = .now
        think("Progress, not a result: \(text)", for: currentRun.delegationID)
    }

    // MARK: - Updates

    private func say(_ content: String, for delegationID: String? = nil) {
        send(.commentary(delegationID: delegationID, content: Self.truncate(content)))
    }

    private func think(_ content: String, for delegationID: String? = nil) {
        send(.thinking(delegationID: delegationID, content: Self.truncate(content)))
    }

    private func send(_ event: LiveClientEvent) {
        guard state == .active, let session else {
            return
        }
        let previousTask = sendTask
        sendTask = Task {
            await previousTask?.value
            await session.send(event)
        }
    }

    private static func truncate(_ content: String) -> String {
        var size = 0
        return String(content.prefix { character in
            size += character.utf8.count
            return size <= maxUpdateSize
        })
    }
}

@MainActor
@Observable
final class PreviewVoiceCallService: VoiceCallServiceProtocol {
    var state: VoiceCallState
    var isAvailable: Bool
    var startDate: Date?
    var lastSpeech: String?
    var lastError: String?

    init(
        state: VoiceCallState = .idle,
        isAvailable: Bool = false,
        startDate: Date? = nil,
        lastSpeech: String? = nil
    ) {
        self.state = state
        self.isAvailable = isAvailable
        self.startDate = startDate
        self.lastSpeech = lastSpeech
    }

    func updateAvailability() {
    }

    func start() {
    }

    func hangUp() {
    }
}
