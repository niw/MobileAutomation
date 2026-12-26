//
//  VoiceSettingsSection.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation
import SwiftUI

struct VoiceSettingsSection: View {
    var hasApiKey: Bool

    @AppStorage(Configuration.UserDefaultsKey.isVoiceCallEnabled)
    private var isEnabled: Bool = Configuration.Defaults.isVoiceCallEnabled

    var body: some View {
        Section {
            Toggle(
                "Voice Call",
                isOn: Binding(
                    get: { isEnabled && hasApiKey },
                    set: { isEnabled = $0 }
                )
            )
            .disabled(!hasApiKey)
        } header: {
            Text("Voice")
        } footer: {
            if hasApiKey {
                Text("Adds a phone button to talk with the agent through GPT-Live. OpenAI receives the microphone audio and charges $0.05 per minute, also while nobody speaks.")
            } else {
                Label(
                    "Voice calls need an OpenAI API key. To add it, select OpenAI as the provider above.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.orange)
            }
        }
    }
}

#Preview {
    Form {
        VoiceSettingsSection(hasApiKey: true)
    }
}
