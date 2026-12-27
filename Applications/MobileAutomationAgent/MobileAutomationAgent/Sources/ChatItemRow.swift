//
//  ChatItemRow.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI
import UIKit

struct ChatItemRow: View {
    var item: ChatItem

    @Environment(AnyAgentService.self)
    private var service

    @Environment(Chat.self)
    private var chat

    @Environment(UserRequestCenter.self)
    private var requests

    var body: some View {
        content
            .contextMenu {
                if let message = item.message {
                    Button {
                        UIPasteboard.general.string = message.text
                    } label: {
                        Label("Copy", systemImage: "document.on.document")
                    }
                }
                if canDelete {
                    Button(role: .destructive) {
                        service.delete(item)
                    } label: {
                        // The rest of the turn makes no sense alone.
                        Label(item.turnID == nil ? "Delete" : "Delete with Reply", systemImage: "trash")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: isFromUser ? .trailing : .leading)
    }

    private var canDelete: Bool {
        if item.isPending {
            return false
        }
        guard let turn = item.turnID.flatMap({ chat.turn($0) }) else {
            return true
        }
        // The current work needs its turn.
        let isWaiting = requests.pending != nil && turn.id == chat.lastTurn?.id
        return turn.state != .running && !isWaiting
    }

    private var isFromUser: Bool {
        if case .user = item.content {
            return true
        }
        return false
    }

    @ViewBuilder
    private var content: some View {
        switch item.content {
        case .user(let text):
            MessageBubble(text: text, isSpoken: item.isSpoken)
                .opacity(item.isPending ? 0.5 : 1)
        case .reply(let text):
            ReplyText(text: text, isSpoken: item.isSpoken)
        case .turn:
            if let turn = item.turnID.flatMap({ chat.turn($0) }) {
                TurnPill(turn: turn)
            }
        case .error(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.red)
        }
    }
}

#Preview {
    VStack(spacing: 12) {
        ChatItemRow(item: ChatItem(content: .user("Turn off Wi-Fi")))
        ChatItemRow(item: ChatItem(content: .reply("Wi-Fi is off.")))
        ChatItemRow(item: ChatItem(content: .error("The connection was lost.")))
    }
    .padding()
    .previewEnvironment()
}
