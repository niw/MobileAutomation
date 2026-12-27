//
//  ChatView.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

struct ChatView: View {
    @Environment(Chat.self)
    private var chat

    @Environment(UserRequestCenter.self)
    private var requests

    @Environment(SetupService.self)
    private var setup

    @State
    private var position = ScrollPosition(edge: .bottom)

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(chat.days) { day in
                    Section {
                        ForEach(visibleItems(of: day)) { item in
                            ChatItemRow(item: item)
                        }
                    } header: {
                        ChatDayHeader(day: day)
                    }
                }
                if let request = requests.pending {
                    if let items = request.setupItems {
                        SetupCard(
                            title: request.text,
                            items: items,
                            onContinue: {
                                requests.respond(.ready, to: request.id)
                            },
                            onClose: {
                                requests.respond(.dismissed, to: request.id)
                            }
                        )
                    } else {
                        QuestionCard(request: request)
                    }
                } else if let card = setup.card {
                    SetupCard(items: card.items, onClose: setup.closeCard)
                }
            }
            .padding()
        }
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(.top, for: .alignment)
        .scrollPosition($position)
        .scrollDismissesKeyboard(.interactively)
        .overlay {
            if chat.isEmpty, setup.card == nil {
                ContentUnavailableView(
                    "What can I do for you?",
                    systemImage: "iphone.gen3",
                    description: Text("For example, “Open Settings and turn off Wi-Fi.”")
                )
            }
        }
        .safeAreaBar(edge: .bottom) {
            ChatComposer {
                position.scrollTo(edge: .bottom)
            }
        }
    }

    private func visibleItems(of day: ChatDay) -> [ChatItem] {
        day.items.filter { item in
            switch item.content {
            case .turn:
                // A plain answer needs no details.
                item.turnID.flatMap { chat.turn($0) }.map { turn in
                    turn.state == .running || turn.actionCount > 0
                } ?? false
            case .user, .reply, .error:
                // The card shows the text of a pending request.
                item.id != requests.pending?.id
            }
        }
    }
}

#Preview("Empty") {
    NavigationStack {
        ChatView()
    }
    .previewEnvironment()
}

#Preview("Conversation") {
    NavigationStack {
        ChatView()
    }
    .environment(Chat.sample)
    .previewEnvironment()
}

#Preview("Question") {
    let requests = UserRequestCenter()
    requests.present(UserRequest(.init(text: "Send “See you at 7” to Alex?", choices: ["Send", "Don't Send"])))
    return NavigationStack {
        ChatView()
    }
    .environment(Chat.sample)
    .environment(requests)
    .previewEnvironment()
}
