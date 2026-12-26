//
//  ModelSettingsSection.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import Foundation
import SwiftUI

struct ModelSettingsSection: View {
    @Binding
    var hasOpenAIKey: Bool

    @Binding
    var errorMessage: String?

    @State
    private var hasAnthropicKey: Bool = false

    @AppStorage(Configuration.UserDefaultsKey.provider)
    private var provider: AgentProvider = Configuration.Defaults.provider

    @AppStorage(Configuration.UserDefaultsKey.anthropicModel)
    private var anthropicModel: String?

    @AppStorage(Configuration.UserDefaultsKey.openaiModel)
    private var openaiModel: String?

    @AppStorage(Configuration.UserDefaultsKey.effort)
    private var effort: EffortSetting = Configuration.Defaults.effort

    @AppStorage(Configuration.UserDefaultsKey.isFastModeEnabled)
    private var isFastModeEnabled: Bool = Configuration.Defaults.isFastModeEnabled

    var body: some View {
        Section {
            Picker("Provider", selection: $provider) {
                ForEach(AgentProvider.allCases) { value in
                    Text(value.displayName).tag(value)
                }
            }
            switch provider {
            case .anthropic:
                ApiKeySecureField(
                    providerName: provider.displayName,
                    keyName: .anthropic,
                    hasStoredKey: $hasAnthropicKey,
                    errorMessage: $errorMessage
                )
                modelField($anthropicModel, default: Configuration.Defaults.anthropicModel)
                speedRows
            case .openai:
                ApiKeySecureField(
                    providerName: provider.displayName,
                    keyName: .openai,
                    hasStoredKey: $hasOpenAIKey,
                    errorMessage: $errorMessage
                )
                modelField($openaiModel, default: Configuration.Defaults.openaiModel)
                speedRows
            case .foundationModel:
                LabeledContent("Status") {
                    FoundationModelAvailabilityLabel()
                }
            }
        } header: {
            Text("Model")
        } footer: {
            footer
        }
    }

    private func modelField(_ model: Binding<String?>, default defaultModel: String) -> some View {
        LabeledContent("Model") {
            TextField(
                defaultModel,
                text: Binding(
                    get: { model.wrappedValue ?? "" },
                    set: { value in
                        model.wrappedValue = value.isEmpty ? nil : value
                    }
                )
            )
            .multilineTextAlignment(.trailing)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        }
    }

    @ViewBuilder
    private var speedRows: some View {
        Picker("Reasoning Effort", selection: $effort) {
            ForEach(EffortSetting.allCases) { value in
                Text(value.displayName).tag(value)
            }
        }
        if supportsFastMode {
            Toggle("Fast Mode", isOn: $isFastModeEnabled)
        }
    }

    private var supportsFastMode: Bool {
        switch provider {
        case .anthropic:
            Configuration.supportsFastMode(
                anthropicModel: anthropicModel ?? Configuration.Defaults.anthropicModel
            )
        case .openai:
            true
        case .foundationModel:
            false
        }
    }

    @ViewBuilder
    private var footer: some View {
        if provider == .foundationModel {
            Text("Runs on this device with Apple Intelligence. It does not receive screenshots.")
        } else if supportsFastMode {
            Text("The API key is stored in the Keychain. Low effort is the fastest. Fast Mode costs more for each request.")
        } else {
            Text("The API key is stored in the Keychain. Low effort is the fastest.")
        }
    }
}

#Preview {
    @Previewable @State
    var hasOpenAIKey = false
    @Previewable @State
    var errorMessage: String?
    Form {
        ModelSettingsSection(hasOpenAIKey: $hasOpenAIKey, errorMessage: $errorMessage)
    }
}
