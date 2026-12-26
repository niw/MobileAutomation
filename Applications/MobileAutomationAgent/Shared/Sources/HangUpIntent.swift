//
//  HangUpIntent.swift
//  Shared
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import AppIntents
import Foundation

/// The app adds this to `AppDependencyManager`, because the widget extension
/// has no access to the voice call.
struct VoiceCallControl: Sendable {
    var hangUp: @MainActor @Sendable () -> Void
}

/// Ends the voice call from the Live Activity. iOS runs this in the app.
struct HangUpIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Hang Up"
    static let isDiscoverable = false

    @Dependency
    private var voiceCallControl: VoiceCallControl

    @MainActor
    func perform() async throws -> some IntentResult {
        voiceCallControl.hangUp()
        return .result()
    }
}
