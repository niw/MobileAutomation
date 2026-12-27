//
//  TranscriptPictureInPicture.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import AVKit
import Foundation
import Observation

/// Keeps the work of the agent visible in a floating window while other
/// apps are open.
///
/// NOTE: iOS starts the window only at the moment when the user leaves this app.
/// This therefore has to be ready before, and the window stays open as long as
/// there may be something new to show.
@MainActor
@Observable
final class TranscriptPictureInPicture {
    /// What the app is doing, which decides whether there is a window.
    struct Activity: Equatable {
        var isRunning: Bool
        var isInCall: Bool
        /// `nil` until the call is connected.
        var callStartDate: Date?
        var isRequestPending: Bool

        /// Whether the window appears when the user leaves the app.
        var startsWindow: Bool {
            isRunning || isInCall
        }

        /// Whether an open window stays.
        var keepsWindow: Bool {
            startsWindow || isRequestPending
        }
    }

    /// Collects changes that come together, such as a text and the action after
    /// it.
    private static let updateDelay: Duration = .milliseconds(100)
    /// Lets the user read the result.
    private static let closeDelay: Duration = .seconds(10)

    static var isSupported: Bool {
        AVPictureInPictureController.isPictureInPictureSupported()
    }

    /// The window that can open when the user leaves the app. `nil` if the
    /// setting is off.
    private(set) var window: PictureInPictureWindow?

    @ObservationIgnored
    private let chat: Chat

    @ObservationIgnored
    private let activity: @MainActor () -> Activity

    /// Receives whether the window needs an active audio session.
    @ObservationIgnored
    private let onAudioSessionUseChange: (Bool) -> Void

    @ObservationIgnored
    private var observationTasks: [Task<Void, Never>] = []

    @ObservationIgnored
    private var updateTask: Task<Void, Never>?

    @ObservationIgnored
    private var closeTask: Task<Void, Never>?

    @ObservationIgnored
    private var shownFrame: PictureInPictureFrame?

    init(
        chat: Chat,
        activity: @escaping @MainActor () -> Activity,
        onAudioSessionUseChange: @escaping (Bool) -> Void
    ) {
        self.chat = chat
        self.activity = activity
        self.onAudioSessionUseChange = onAudioSessionUseChange
    }

    /// Follows the setting, which can change only while this app is open.
    func updateAvailability() {
        if Configuration.isFloatingTranscriptEnabled, Self.isSupported {
            setUp()
            // The style may be another one.
            showFrame()
        } else {
            tearDown()
        }
    }

    func appDidBecomeActive() {
        window?.stop()
        refresh()
    }

    private func setUp() {
        guard window == nil else {
            return
        }
        makeWindow()
        observationTasks = [
            Task { [weak self, activity] in
                for await activity in Observations({ activity() }) {
                    self?.apply(activity)
                }
            },
            Task { [weak self] in
                for await _ in Observations({ [weak self] in self?.content }) {
                    self?.scheduleUpdate()
                }
            },
        ]
    }

    private func tearDown() {
        guard let window else {
            return
        }
        for task in observationTasks {
            task.cancel()
        }
        observationTasks = []
        updateTask?.cancel()
        updateTask = nil
        closeTask?.cancel()
        closeTask = nil
        window.invalidate()
        self.window = nil
        onAudioSessionUseChange(false)
    }

    private func makeWindow() {
        let window = PictureInPictureWindow()
        window.startsAutomatically = activity().startsWindow
        window.onStart = { [weak self] in
            self?.refresh()
        }
        self.window = window
        refresh()
    }

    private func apply(_ activity: Activity) {
        // iOS does not allow the window without an active session.
        onAudioSessionUseChange(activity.keepsWindow)
        window?.startsAutomatically = activity.startsWindow

        if activity.keepsWindow {
            closeTask?.cancel()
            closeTask = nil
        } else if closeTask == nil {
            closeTask = Task { [weak self] in
                try? await Task.sleep(for: Self.closeDelay)
                guard let self, !Task.isCancelled else {
                    return
                }
                closeTask = nil
                closeWindow()
            }
        }
    }

    private func closeWindow() {
        guard let window, window.isOpen else {
            return
        }
        window.invalidate()
        makeWindow()
    }

    // MARK: - Content

    private var content: PictureInPictureContent {
        let activity = activity()
        guard let turn = chat.lastTurn else {
            return PictureInPictureContent(turn: nil)
        }
        // Work that ended before the call has nothing to do with it.
        let isOutdated = activity.isInCall && !activity.isRunning && !activity.isRequestPending &&
            turn.startDate < activity.callStartDate ?? .distantFuture
        return PictureInPictureContent(turn: isOutdated ? nil : turn)
    }

    private func scheduleUpdate() {
        guard updateTask == nil else {
            return
        }
        updateTask = Task { [weak self] in
            try? await Task.sleep(for: Self.updateDelay)
            guard let self, !Task.isCancelled else {
                return
            }
            updateTask = nil
            showFrame()
        }
    }

    private var frame: PictureInPictureFrame {
        PictureInPictureFrame(content: content, style: Configuration.floatingTranscriptStyle)
    }

    private func showFrame() {
        let frame = frame
        guard frame != shownFrame else {
            return
        }
        show(frame)
    }

    /// Shows the frame again, because iOS may drop the last frame while the
    /// app is in the background without a window.
    private func refresh() {
        show(frame)
    }

    private func show(_ frame: PictureInPictureFrame) {
        guard let window else {
            return
        }
        do {
            shownFrame = try window.show(frame) ? frame : nil
        } catch {
            print("Error rendering the floating transcript: \(error)")
        }
    }
}
