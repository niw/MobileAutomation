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

struct CapturedScreen {
    var pngData: Data
    var imageSize: CGSize
}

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
    /// Size of the last image returned by `capture`, or `.zero` before the
    /// first one.
    var imageSize: CGSize { get }

    func start()
    func stop()
    func capture(settle: Duration, scale: CGFloat) async -> CapturedScreen?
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

    var imageSize: CGSize {
        service.imageSize
    }

    func start() {
        service.start()
    }

    func stop() {
        service.stop()
    }

    func capture(settle: Duration, scale: CGFloat) async -> CapturedScreen? {
        await service.capture(settle: settle, scale: scale)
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
    private(set) var imageSize: CGSize = .zero

    func start() {
        state = .failed(message: "Screen capture requires a real device.")
    }

    func stop() {
        state = .idle
    }

    func capture(settle: Duration, scale: CGFloat) async -> CapturedScreen? {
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
    private(set) var imageSize: CGSize = .zero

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

    func capture(settle: Duration, scale: CGFloat) async -> CapturedScreen? {
        if settle > .zero {
            try? await Task.sleep(for: settle)
        }
        guard let frameOutput else {
            return nil
        }
        let captured = await Task.detached {
            frameOutput.render(scale: scale)
        }.value
        // Capture may have stopped while rendering.
        guard let captured, self.frameOutput === frameOutput else {
            return nil
        }
        imageSize = captured.imageSize
        return captured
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
        imageSize = .zero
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
    var imageSize: CGSize

    init(
        state: ScreenCaptureState = .idle,
        imageSize: CGSize = .zero
    ) {
        self.state = state
        self.imageSize = imageSize
    }

    func start() {
    }

    func stop() {
    }

    func capture(settle: Duration, scale: CGFloat) async -> CapturedScreen? {
        nil
    }
}
