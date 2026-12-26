//
//  VoiceCallButton.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation
import SwiftUI

struct VoiceCallButton: View {
    /// Whether a new call can start. A call in progress can always be ended.
    var canStart: Bool

    @Environment(AnyVoiceCallService.self)
    private var voiceCall

    var body: some View {
        switch voiceCall.state {
        case .idle:
            Button {
                voiceCall.start()
            } label: {
                Label("Call", systemImage: "phone.fill")
            }
            .disabled(!canStart)
        case .connecting:
            Button {
                voiceCall.hangUp()
            } label: {
                ProgressView()
            }
            .accessibilityLabel("Cancel Call")
        case .active:
            Button(role: .destructive) {
                voiceCall.hangUp()
            } label: {
                Label("Hang Up", systemImage: "phone.down.fill")
            }
            .tint(.red)
        case .ending:
            Button {
            } label: {
                Label("Hanging Up", systemImage: "phone.down.fill")
            }
            .disabled(true)
        }
    }
}

#Preview {
    VStack(spacing: 24) {
        ForEach([VoiceCallState.idle, .connecting, .active, .ending], id: \.self) { state in
            VoiceCallButton(canStart: true)
                .environment(PreviewVoiceCallService(state: state).eraseToAnyVoiceCallService())
        }
    }
}
