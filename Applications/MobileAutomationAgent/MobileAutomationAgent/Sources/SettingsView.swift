//
//  SettingsView.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/19/26.
//

import Foundation
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss)
    private var dismiss

    @State
    private var errorMessage: String?

    @State
    private var hasOpenAIKey: Bool = false

    var body: some View {
        Form {
            ModelSettingsSection(hasOpenAIKey: $hasOpenAIKey, errorMessage: $errorMessage)
            VoiceSettingsSection(hasApiKey: hasOpenAIKey)
            if TranscriptPictureInPicture.isSupported {
                FloatingTranscriptSettingsSection()
            }
            SetupSettingsSection()
            AdvancedSettingsSection()
            ChatSettingsSection()
        }
        .onAppear {
            // The key field is shown only for OpenAI, but voice calls need the
            // key with any provider.
            hasOpenAIKey = (try? AgentServiceKeyStore.read(for: .openai)) != nil
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    dismiss()
                } label: {
                    Label("Done", systemImage: "checkmark")
                }
            }
        }
        .alert(
            "Error",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { newValue in
                    if !newValue {
                        errorMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
    .previewEnvironment()
}
