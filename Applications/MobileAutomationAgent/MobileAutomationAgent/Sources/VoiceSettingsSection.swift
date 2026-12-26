//
//  VoiceSettingsSection.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation
import SwiftUI

struct VoiceSettingsSection: View {
    /// The key field is shown here unless the provider's section has it.
    var showsApiKeyField: Bool

    @Binding
    var hasApiKey: Bool

    @Binding
    var errorMessage: String?

    @AppStorage(Configuration.UserDefaultsKey.isVoiceCallEnabled)
    private var isEnabled: Bool = Configuration.Defaults.isVoiceCallEnabled

    var body: some View {
        Section {
            Toggle("Voice Call (GPT-Live)", isOn: $isEnabled)
                .disabled(!hasApiKey)
        } header: {
            Text("Voice")
        } footer: {
            if hasApiKey {
                Text("Adds a phone button to talk with the agent. The microphone audio is sent to OpenAI during a call. A call costs $0.05 per minute, also while nobody speaks. The agent's model is billed separately.")
            } else {
                Text("Voice calls need an OpenAI API key.")
            }
        }

        if showsApiKeyField {
            ApiKeySecureField(
                title: "OpenAI API Key",
                placeholder: "sk-...",
                keyName: .openai,
                hasStoredKey: $hasApiKey,
                errorMessage: $errorMessage
            )
        }
    }
}

#Preview {
    @Previewable @State
    var hasApiKey = false
    @Previewable @State
    var errorMessage: String?
    NavigationStack {
        Form {
            VoiceSettingsSection(
                showsApiKeyField: true,
                hasApiKey: $hasApiKey,
                errorMessage: $errorMessage
            )
        }
    }
}
