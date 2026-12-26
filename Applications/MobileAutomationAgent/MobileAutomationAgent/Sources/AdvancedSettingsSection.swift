//
//  AdvancedSettingsSection.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import Foundation
import SwiftUI

struct AdvancedSettingsSection: View {
    @AppStorage(Configuration.UserDefaultsKey.provider)
    private var provider: AgentProvider = Configuration.Defaults.provider

    @AppStorage(Configuration.UserDefaultsKey.agentMaxSteps)
    private var maxSteps: Int?

    @AppStorage(Configuration.UserDefaultsKey.agentMaxTokens)
    private var maxTokens: Int?

    var body: some View {
        Section {
            numberField("Max Steps", value: $maxSteps, default: Configuration.Defaults.agentMaxSteps)
            // The Foundation Model has no such limit.
            if provider != .foundationModel {
                numberField("Max Output Tokens", value: $maxTokens, default: Configuration.Defaults.agentMaxTokens)
            }
        } header: {
            Text("Advanced")
        } footer: {
            Text("Max Steps is the limit for each goal, and for each request in a voice call.")
        }
    }

    private func numberField(
        _ title: LocalizedStringKey,
        value: Binding<Int?>,
        default defaultValue: Int
    ) -> some View {
        LabeledContent(title) {
            TextField("\(defaultValue)", value: value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
        }
    }
}

#Preview {
    Form {
        AdvancedSettingsSection()
    }
}
