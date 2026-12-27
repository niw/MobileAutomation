//
//  ApiKeyRow.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

struct ApiKeyRow: View {
    @Environment(AnyAgentService.self)
    private var service

    @Environment(\.openAgentSettings)
    private var openSettings

    var body: some View {
        SetupRow(
            title: "API Key",
            systemImage: "key.fill",
            status: service.missingKeyProvider == nil ? .ready : .inactive,
            message: message
        ) {
            if service.missingKeyProvider == nil {
                Button("Settings", action: openSettings.callAsFunction)
                    .buttonStyle(.bordered)
            } else {
                Button("Add", action: openSettings.callAsFunction)
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private var message: Text {
        if let provider = service.missingKeyProvider {
            Text("The agent needs a key for \(provider.displayName)")
        } else {
            Text("Ready")
        }
    }
}

#Preview {
    VStack {
        ApiKeyRow()
        ApiKeyRow()
            .environment(PreviewAgentService(missingKeyProvider: .anthropic).eraseToAnyAgentService())
    }
    .padding()
    .previewEnvironment()
}
