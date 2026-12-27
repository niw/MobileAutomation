//
//  AgentDevice.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import MobileAutomationSupport

typealias ScreenCapture = @Sendable () async -> ScreenBitmap?

typealias ScreenSettle = @Sendable (ContinuousClock.Instant) async -> Void

/// What a run uses of the app, and of the device it controls. The controller and the screen
/// capture may be missing, and may come and go during a run.
struct AgentDevice: Sendable {
    var controller: @MainActor @Sendable () -> Client?
    var isCapturing: @MainActor @Sendable () -> Bool
    /// Whether the user has a Japanese keyboard in the settings of iOS.
    var hasJapaneseKeyboard: @MainActor @Sendable () -> Bool
    var captureScreen: ScreenCapture
    var settleScreen: ScreenSettle
    /// Returns the parts of the chat with these keywords.
    var searchChat: @MainActor @Sendable ([String]) async -> String
}
