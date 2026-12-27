//
//  LiveSession.swift
//  VoiceSupport
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import AVFoundation
import Foundation
@preconcurrency import WebRTC

/// One GPT-Live voice call over WebRTC. WebRTC records the microphone and plays
/// the voice itself. An instance can't be reused after the call.
///
/// `connect()` must be called while the app is in the foreground, because iOS
/// does not let an app start to record in the background.
public final actor LiveSession {
    private static let gatheringTimeout: Duration = .seconds(1)
    private static let startTimeout: Duration = .seconds(20)
    private static let closeTimeout: Duration = .seconds(15)

    /// Ends when the call is over and its audio has stopped. Throws when the
    /// call ended for any other reason than `close()`.
    public nonisolated let events: AsyncThrowingStream<LiveServerEvent, any Error>

    private let continuation: AsyncThrowingStream<LiveServerEvent, any Error>.Continuation
    private let request: LiveSessionRequest
    private let urlSession: URLSession
    private let observer = LiveSessionObserver()

    private var factory: RTCPeerConnectionFactory?
    private var peerConnection: RTCPeerConnection?
    private var dataChannel: RTCDataChannel?
    private var microphone: RTCAudioTrack?
    private var gathering: CheckedContinuation<Void, Never>?
    private var hasGatheredCandidates = false
    private var timeoutTask: Task<Void, Never>?
    private var isStarted = false
    private var isClosing = false
    private var isFinished = false

    public init(
        apiKey: String,
        model: String,
        instructions: String,
        urlSession: URLSession = .shared
    ) {
        request = LiveSessionRequest(apiKey: apiKey, model: model, instructions: instructions)
        self.urlSession = urlSession
        (events, continuation) = AsyncThrowingStream.makeStream()
    }

    /// Returns once the connection is set up. `events` then reports `started`,
    /// or the error.
    public func connect() async {
        do {
            try await open()
        } catch {
            finish(throwing: error)
        }
    }

    /// Does nothing before `started` and after the end of the call.
    public func send(_ event: LiveClientEvent) {
        guard isStarted, !isFinished,
              let dataChannel, dataChannel.readyState == .open,
              let data = try? JSONEncoder().encode(event)
        else {
            return
        }
        dataChannel.sendData(RTCDataBuffer(data: data, isBinary: false))
    }

    /// Stops listening and speaking at once. `events` ends when the server has
    /// confirmed the end of the session.
    public func close() {
        guard !isFinished, !isClosing else {
            return
        }
        guard isStarted else {
            finish()
            return
        }
        isClosing = true
        microphone?.isEnabled = false
        for receiver in peerConnection?.receivers ?? [] {
            receiver.track?.isEnabled = false
        }
        send(.close)
        finish(after: Self.closeTimeout, throwing: nil)
    }

    private func open() async throws {
        guard peerConnection == nil, !isFinished else {
            return
        }
        Self.configureAudioSession()

        // NOTE: Sending can fail with `EPIPE`, depending on the network. WebRTC
        // handles the error, but the signal would end the process.
        signal(SIGPIPE, SIG_IGN)

        let factory = RTCPeerConnectionFactory()
        let configuration = RTCConfiguration()
        configuration.sdpSemantics = .unifiedPlan
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let peerConnection = factory.peerConnection(
            with: configuration,
            constraints: constraints,
            delegate: observer
        ) else {
            throw LiveSessionError.setupFailed
        }
        self.factory = factory
        self.peerConnection = peerConnection

        let signals = observer.signals
        Task { [weak self] in
            for await signal in signals {
                await self?.handle(signal)
            }
        }

        let microphone = factory.audioTrack(
            with: factory.audioSource(with: constraints),
            trackId: "microphone"
        )
        peerConnection.add(microphone, streamIds: ["microphone"])
        self.microphone = microphone

        guard let dataChannel = peerConnection.dataChannel(
            forLabel: "oai-events",
            configuration: RTCDataChannelConfiguration()
        ) else {
            throw LiveSessionError.setupFailed
        }
        dataChannel.delegate = observer
        self.dataChannel = dataChannel

        try await setLocalOffer(for: peerConnection, constraints: constraints)
        await waitForCandidates()
        try checkOpen()
        guard let offer = peerConnection.localDescription?.sdp else {
            throw LiveSessionError.setupFailed
        }
        let answer = try await request.send(offer: offer, using: urlSession)
        try checkOpen()
        try await setRemoteAnswer(answer, for: peerConnection)
        try checkOpen()
        if !isStarted {
            finish(after: Self.startTimeout, throwing: LiveSessionError.timedOut)
        }
    }

    private func checkOpen() throws {
        if isFinished {
            throw CancellationError()
        }
    }

    private func setLocalOffer(
        for peerConnection: RTCPeerConnection,
        constraints: RTCMediaConstraints
    ) async throws {
        let sdp = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, any Error>) in
            peerConnection.offer(for: constraints) { description, error in
                if let description {
                    continuation.resume(returning: description.sdp)
                } else {
                    continuation.resume(throwing: error ?? LiveSessionError.setupFailed)
                }
            }
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            peerConnection.setLocalDescription(RTCSessionDescription(type: .offer, sdp: sdp)) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func setRemoteAnswer(_ sdp: String, for peerConnection: RTCPeerConnection) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            peerConnection.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: sdp)) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    /// The offer is sent only once, so it has to contain the candidates. One
    /// slow network interface must not hold up the call, and the ones found in
    /// time are enough.
    private func waitForCandidates() async {
        guard !hasGatheredCandidates, !isFinished else {
            return
        }
        let timeoutTask = Task {
            try await Task.sleep(for: Self.gatheringTimeout)
            finishGathering()
        }
        await withCheckedContinuation { continuation in
            gathering = continuation
        }
        timeoutTask.cancel()
    }

    private func finishGathering() {
        hasGatheredCandidates = true
        gathering?.resume()
        gathering = nil
    }

    private func handle(_ signal: LiveSessionObserver.Signal) {
        guard !isFinished else {
            return
        }
        switch signal {
        case .gatheredCandidates:
            finishGathering()
        case .connectionFailed, .channelClosed:
            finish(throwing: isClosing ? nil : LiveSessionError.connectionLost)
        case .message(let data):
            guard let event = try? JSONDecoder().decode(LiveServerEvent.self, from: data) else {
                return
            }
            handle(event)
        }
    }

    private func handle(_ event: LiveServerEvent) {
        switch event {
        case .started:
            isStarted = true
            timeoutTask?.cancel()
            timeoutTask = nil
        case .closed:
            continuation.yield(event)
            finish(throwing: isClosing ? nil : LiveSessionError.connectionLost)
            return
        case .error(_, let message) where !isStarted:
            finish(throwing: LiveSessionError.failed(message: message))
            return
        default:
            break
        }
        continuation.yield(event)
    }

    private func finish(after duration: Duration, throwing error: LiveSessionError?) {
        timeoutTask?.cancel()
        timeoutTask = Task {
            try? await Task.sleep(for: duration)
            if !Task.isCancelled {
                finish(throwing: error)
            }
        }
    }

    private func finish(throwing error: (any Error)? = nil) {
        guard !isFinished else {
            return
        }
        isFinished = true
        timeoutTask?.cancel()
        timeoutTask = nil
        finishGathering()
        observer.finish()
        dataChannel?.close()
        peerConnection?.close()
        dataChannel = nil
        microphone = nil
        peerConnection = nil
        factory = nil
        continuation.finish(throwing: error)
    }

    /// WebRTC activates the audio session with these values when the call
    /// starts, and deactivates it at the end.
    private static func configureAudioSession() {
#if os(iOS)
        let configuration = RTCAudioSessionConfiguration.webRTC()
        configuration.category = AVAudioSession.Category.playAndRecord.rawValue
        configuration.mode = AVAudioSession.Mode.voiceChat.rawValue
        // Without mixing, an app that the agent opens and that plays audio
        // would interrupt the call.
        configuration.categoryOptions = [.mixWithOthers, .defaultToSpeaker, .allowBluetoothHFP]
        RTCAudioSessionConfiguration.setWebRTC(configuration)
#endif
    }
}
