//
//  PictureInPictureWindow.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import AVFoundation
import AVKit
import CoreMedia
import Foundation

/// A floating window that shows single frames instead of a video.
@MainActor
final class PictureInPictureWindow: NSObject {
    let sourceView = PictureInPictureSourceView.LayerView()

    /// Called when the window appears.
    var onStart: (() -> Void)?

    private let controller: AVPictureInPictureController
    private let synchronizer = AVSampleBufferRenderSynchronizer()
    private let receiver: AVSampleBufferVideoRenderer.Receiver
    // The controller does not retain it.
    private let playbackDelegate = PlaybackDelegate()

    /// Only for a device that supports it. Otherwise iOS creates no controller.
    override init() {
        let displayLayer = sourceView.displayLayer
        // NOTE: The window is black in the screenshots of the agent. A change of
        // its content would otherwise look like a reaction to the input of the
        // agent, and send another image to the provider.
        displayLayer.preventsCapture = true
        receiver = synchronizer.sampleBufferReceiver(adding: displayLayer.sampleBufferRenderer)
        controller = AVPictureInPictureController(contentSource: .init(
            sampleBufferDisplayLayer: displayLayer,
            playbackDelegate: playbackDelegate
        ))
        super.init()
        synchronizer.setRate(1, time: .zero)
        controller.delegate = self
        controller.requiresLinearPlayback = true
    }

    var isOpen: Bool {
        controller.isPictureInPictureActive
    }

    /// Whether the window appears when the user leaves the app.
    var startsAutomatically: Bool {
        get {
            controller.canStartPictureInPictureAutomaticallyFromInline
        }
        set {
            controller.canStartPictureInPictureAutomaticallyFromInline = newValue
        }
    }

    /// Closes the window. It can open again.
    ///
    /// NOTE: iOS ignores this while the app is in the background.
    func stop() {
        controller.stopPictureInPicture()
    }

    /// Closes the window, also while the app is in the background.
    ///
    /// NOTE: The layer shows nothing anymore after its source was removed,
    /// even with a new source. Another window needs another instance.
    func invalidate() {
        controller.contentSource = nil
    }

    /// Returns `false` if iOS did not take the frame.
    func show(_ frame: PictureInPictureFrame) throws -> Bool {
        let sampleBuffer = try PictureInPictureFrameRenderer.render(frame, at: synchronizer.currentTime())
        switch receiver.enqueueImmediately(sampleBuffer) {
        case .enqueued, .enqueuedWithDecodeFailures:
            return true
        case .cancelledDueToFlush, .cancelledDueToFlushRequiredToResume, .cancelledDueToError:
            receiver.flush()
            if case .enqueued = receiver.enqueueImmediately(sampleBuffer) {
                return true
            }
            return false
        @unknown default:
            return false
        }
    }
}

extension PictureInPictureWindow: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        MainActor.assumeIsolated {
            onStart?()
        }
    }
}

/// Makes the window look like a live video that always plays.
private final class PlaybackDelegate: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate, Sendable {
    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {
    }

    func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: .positiveInfinity)
    }

    func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        false
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}
