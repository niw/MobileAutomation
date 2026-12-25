//
//  ScreenCaptureService.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import Foundation
import Observation
#if !targetEnvironment(simulator)
@preconcurrency import ScreenCaptureKit
#endif

enum ScreenCaptureState: Equatable {
    case idle
    case picking
    case starting
    case capturing
    case failed(message: String)
}

@MainActor
protocol ScreenCaptureServiceProtocol: AnyObject, Observable {
    var state: ScreenCaptureState { get }

    func start()
    func stop()
    /// Waits until the screen stops changing after an input sent at `start`.
    func settle(since start: ContinuousClock.Instant) async
    func capture(scale: CGFloat) async -> ScreenBitmap?
}

@MainActor
@Observable
final class AnyScreenCaptureService: ScreenCaptureServiceProtocol {
    private let service: any ScreenCaptureServiceProtocol

    init(_ service: some ScreenCaptureServiceProtocol) {
        self.service = service
    }

    var state: ScreenCaptureState {
        service.state
    }

    func start() {
        service.start()
    }

    func stop() {
        service.stop()
    }

    func settle(since start: ContinuousClock.Instant) async {
        await service.settle(since: start)
    }

    func capture(scale: CGFloat) async -> ScreenBitmap? {
        await service.capture(scale: scale)
    }
}

extension ScreenCaptureServiceProtocol {
    func eraseToAnyScreenCaptureService() -> AnyScreenCaptureService {
        AnyScreenCaptureService(self)
    }
}

#if targetEnvironment(simulator)
@MainActor
@Observable
final class ScreenCaptureService: ScreenCaptureServiceProtocol {
    private(set) var state: ScreenCaptureState = .idle

    func start() {
        state = .failed(message: "Screen capture requires a real device.")
    }

    func stop() {
        state = .idle
    }

    func settle(since start: ContinuousClock.Instant) async {
    }

    func capture(scale: CGFloat) async -> ScreenBitmap? {
        nil
    }
}
#else
/// Captures the full display of the device this app runs on.
///
/// NOTE: `SCScreenshotManager` is unavailable on iOS, so a stream runs for the
/// whole session and `capture` renders its most recent frame.
@MainActor
@Observable
final class ScreenCaptureService: NSObject, ScreenCaptureServiceProtocol {
    private(set) var state: ScreenCaptureState = .idle

    @ObservationIgnored
    private let picker = SCContentSharingPicker.shared

    @ObservationIgnored
    private var stream: SCStream?

    @ObservationIgnored
    private var frameOutput: ScreenFrameOutput?

    func start() {
        switch state {
        case .picking, .starting, .capturing:
            return
        case .idle, .failed:
            break
        }
        guard picker.isAvailable else {
            state = .failed(message: "Screen capture is not available on this device.")
            return
        }
        state = .picking
        var configuration = SCContentSharingPickerConfiguration()
        configuration.showsMicrophoneControl = false
        configuration.showsCameraControl = false
        picker.defaultConfiguration = configuration
        picker.add(self)
        picker.isActive = true
        picker.present()
    }

    func stop() {
        reset(to: .idle)
    }

    /// NOTE: The input has no visible effect when nothing changes for
    /// `unchangedDelay`. Otherwise the effect is over when the screen has been
    /// still for `quietDelay`. Videos and endless animations never are, which
    /// `maxDelay` bounds.
    func settle(since start: ContinuousClock.Instant) async {
        let unchangedDelay: Duration = .milliseconds(300)
        let quietDelay: Duration = .milliseconds(120)
        let maxDelay: Duration = .milliseconds(800)
        while let frameOutput, !Task.isCancelled {
            let deadline = if let lastChange = frameOutput.lastChange, lastChange > start {
                min(lastChange + quietDelay, start + maxDelay)
            } else {
                start + unchangedDelay
            }
            if ContinuousClock.now >= deadline {
                return
            }
            try? await Task.sleep(until: deadline, clock: .continuous)
        }
    }

    func capture(scale: CGFloat) async -> ScreenBitmap? {
        guard let frameOutput else {
            return nil
        }
        let bitmap = await Task.detached {
            frameOutput.render(scale: scale)
        }.value
        // Capture may have stopped while rendering.
        guard self.frameOutput === frameOutput else {
            return nil
        }
        return bitmap
    }

    private func beginCapture(with filter: SCContentFilter) async {
        guard state == .picking else {
            return
        }
        guard filter.style == .display else {
            reset(to: .failed(message: "Select the entire screen to start capture."))
            return
        }
        state = .starting

        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = false
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        let frameOutput = ScreenFrameOutput()
        self.stream = stream
        self.frameOutput = frameOutput
        do {
            try stream.addStreamOutput(
                frameOutput,
                type: .screen,
                sampleHandlerQueue: DispatchQueue(label: "at.niw.MobileAutomationAgent.ScreenFrameOutput")
            )
            try await stream.startCapture()
            guard self.stream === stream else {
                try? await stream.stopCapture()
                return
            }
            state = .capturing
        } catch {
            guard self.stream === stream else {
                return
            }
            reset(to: .failed(message: Self.message(for: error)))
        }
    }

    private func reset(to state: ScreenCaptureState) {
        if let stream, stream.isCapturing {
            Task {
                try? await stream.stopCapture()
            }
        }
        picker.remove(self)
        picker.isActive = false
        stream = nil
        frameOutput = nil
        self.state = state
    }

    private static func message(for error: any Error) -> String {
        let error = error as NSError
        return "\(error.localizedDescription) (\(error.domain) \(error.code))"
    }
}

extension ScreenCaptureService: SCContentSharingPickerObserver {
    nonisolated func contentSharingPicker(
        _ picker: SCContentSharingPicker,
        didUpdateWith filter: SCContentFilter,
        for stream: SCStream?
    ) {
        Task { @MainActor in
            await beginCapture(with: filter)
        }
    }

    nonisolated func contentSharingPicker(
        _ picker: SCContentSharingPicker,
        didCancelFor stream: SCStream?
    ) {
        Task { @MainActor in
            if state == .picking {
                reset(to: .idle)
            }
        }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        Task { @MainActor in
            if state == .picking {
                reset(to: .failed(message: Self.message(for: error)))
            }
        }
    }
}

extension ScreenCaptureService: SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Task { @MainActor in
            guard self.stream === stream else {
                return
            }
            if (error as? SCStreamError)?.code == .userStopped {
                reset(to: .idle)
            } else {
                reset(to: .failed(message: Self.message(for: error)))
            }
        }
    }
}
#endif

@MainActor
@Observable
final class PreviewScreenCaptureService: ScreenCaptureServiceProtocol {
    var state: ScreenCaptureState

    init(state: ScreenCaptureState = .idle) {
        self.state = state
    }

    func start() {
    }

    func stop() {
    }

    func settle(since start: ContinuousClock.Instant) async {
    }

    func capture(scale: CGFloat) async -> ScreenBitmap? {
        nil
    }
}
