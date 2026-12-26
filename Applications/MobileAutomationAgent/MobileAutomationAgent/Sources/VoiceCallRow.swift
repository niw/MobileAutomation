//
//  VoiceCallRow.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import Foundation
import SwiftUI

/// Takes the place of the goal during a call, because the requests come from
/// speech then.
struct VoiceCallRow: View {
    @Environment(AnyVoiceCallService.self)
    private var voiceCall

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .symbolEffect(.variableColor.iterative, isActive: voiceCall.state == .active)
                    .foregroundStyle(voiceCall.state == .active ? .green : .secondary)
                Text(title)
                    .font(.headline)
                Spacer()
                if let startDate = voiceCall.startDate {
                    Text(startDate, style: .timer)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Group {
                if let speech = voiceCall.lastSpeech {
                    Text(speech)
                } else {
                    Text("Say what you want the agent to do.")
                        .foregroundStyle(.secondary)
                }
            }
            // As high as the empty goal, so that the rows below stay in place.
            .lineLimit(2, reservesSpace: true)
        }
    }

    private var title: LocalizedStringKey {
        switch voiceCall.state {
        case .idle, .ending:
            "Hanging Up…"
        case .connecting:
            "Connecting…"
        case .active:
            "In Call"
        }
    }
}

#Preview {
    List {
        VoiceCallRow()
            .environment(PreviewVoiceCallService(state: .connecting).eraseToAnyVoiceCallService())
        VoiceCallRow()
            .environment(
                PreviewVoiceCallService(
                    state: .active,
                    startDate: .now,
                    lastSpeech: "Open Settings and turn off Wi-Fi."
                )
                .eraseToAnyVoiceCallService()
            )
    }
}
