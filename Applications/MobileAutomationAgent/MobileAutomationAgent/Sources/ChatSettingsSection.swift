//
//  ChatSettingsSection.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

struct ChatSettingsSection: View {
    @Environment(AnyAgentService.self)
    private var service

    @Environment(Chat.self)
    private var chat

    @State
    private var isConfirmationPresented: Bool = false

    var body: some View {
        Section {
            Button("Delete Chat History", role: .destructive) {
                isConfirmationPresented = true
            }
            .disabled(chat.isEmpty)
            .confirmationDialog(
                "Delete the whole chat?",
                isPresented: $isConfirmationPresented,
                titleVisibility: .visible
            ) {
                Button("Delete Chat History", role: .destructive) {
                    service.deleteChat()
                }
            } message: {
                Text("This also deletes what the agent remembers, and stops its current work. You can't undo this.")
            }
        } header: {
            Text("Chat")
        } footer: {
            Text("The chat is saved only on this iPhone, without screenshots, and is not in backups. The agent sends recent messages, a summary and what it searches for to the model provider.")
        }
    }
}

#Preview {
    Form {
        ChatSettingsSection()
    }
    .environment(Chat.sample)
    .previewEnvironment()
}
