//
//  ApiKeySecureField.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/19/26.
//

import Foundation
import SwiftUI

struct ApiKeySecureField: View {
    var providerName: String
    var keyName: AgentServiceKeyStore.Name

    @Binding
    var hasStoredKey: Bool

    @Binding
    var errorMessage: String?

    @State
    private var apiKey: String = ""

    @State
    private var isDeletionPresented: Bool = false

    var body: some View {
        LabeledContent("API Key") {
            HStack {
                SecureField("Not Set", text: $apiKey)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: apiKey) { _, newValue in
                        updateApiKey(newValue)
                    }
                if hasStoredKey {
                    Button(role: .destructive) {
                        isDeletionPresented = true
                    } label: {
                        Label("Delete API Key", systemImage: "xmark.circle.fill")
                            .labelStyle(.iconOnly)
                            // A larger area to tap, without a higher row.
                            .padding(12)
                            .contentShape(.rect)
                            .padding(-12)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
                    .confirmationDialog(
                        "Delete the \(providerName) API key from this device?",
                        isPresented: $isDeletionPresented,
                        titleVisibility: .visible
                    ) {
                        Button("Delete API Key", role: .destructive) {
                            apiKey = ""
                        }
                    }
                }
            }
        }
        .onAppear {
            loadKey()
        }
    }

    private func loadKey() {
        do {
            if let value = try AgentServiceKeyStore.read(for: keyName) {
                apiKey = value
                hasStoredKey = true
            } else {
                apiKey = ""
                hasStoredKey = false
            }
        } catch {
            apiKey = ""
            hasStoredKey = false
            errorMessage = error.localizedDescription
        }
    }

    private func updateApiKey(_ value: String) {
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if trimmedValue.isEmpty {
                try AgentServiceKeyStore.delete(name: keyName)
                hasStoredKey = false
            } else {
                try AgentServiceKeyStore.write(trimmedValue, for: keyName)
                hasStoredKey = true
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    @Previewable @State
    var hasStoredKey = false
    @Previewable @State
    var errorMessage: String?
    NavigationStack {
        Form {
            ApiKeySecureField(
                providerName: "Anthropic",
                keyName: .anthropic,
                hasStoredKey: $hasStoredKey,
                errorMessage: $errorMessage
            )
        }
    }
}
