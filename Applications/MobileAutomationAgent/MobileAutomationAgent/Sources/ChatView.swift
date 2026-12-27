//
//  ChatView.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

struct ChatView: View {
    private struct ScrollState: Equatable {
        var contentHeight: CGFloat
        var visibleHeight: CGFloat
        var isAtBottom: Bool

        init(_ geometry: ScrollGeometry) {
            contentHeight = geometry.contentSize.height
            visibleHeight = geometry.containerSize.height
            isAtBottom = geometry.uncoveredTop + visibleHeight > contentHeight - 10
        }
    }

    var isComposerFocused: FocusState<Bool>.Binding

    @Environment(Chat.self)
    private var chat

    @Environment(UserRequestCenter.self)
    private var requests

    @Environment(SetupService.self)
    private var setup

    @State
    private var position = ScrollPosition(edge: .bottom)

    /// The distance between the visible part and the end of the content, while
    /// older days are added above it.
    @State
    private var keptDistance: CGFloat?

    var body: some View {
        ScrollView {
            // NOTE: `LazyVStack` only estimates the height of most messages, so
            // that the chat jumps when it scrolls to the end or gets older days.
            // The chat has only a few days at a time.
            VStack(spacing: 12) {
                if !chat.olderDayIDs.isEmpty {
                    ProgressView()
                }
                ForEach(chat.isLoaded ? chat.days : []) { day in
                    ChatDayHeader(day: day)
                    ForEach(visibleItems(of: day)) { item in
                        ChatItemRow(item: item)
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
            // An empty stack would leave no width for the overlay.
            .frame(maxWidth: .infinity)
            .padding()
        }
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(.top, for: .alignment)
        .scrollPosition($position)
        .onScrollGeometryChange(for: ScrollState.self, of: ScrollState.init) { oldState, state in
            if let distance = keptDistance, state.contentHeight > oldState.contentHeight {
                keptDistance = nil
                position.scrollTo(y: state.contentHeight - distance)
                return
            }
            // The default anchor does not follow content that was shorter than
            // the screen before, also when the keyboard appears.
            let hasLessSpace = state.contentHeight > oldState.contentHeight ||
                state.visibleHeight < oldState.visibleHeight
            if oldState.isAtBottom, !state.isAtBottom, hasLessSpace {
                position.scrollTo(edge: .bottom)
            }
        }
        // Adding content above would disturb a scroll in progress.
        .onScrollPhaseChange { _, phase, context in
            keptDistance = nil
            let geometry = context.geometry
            guard phase == .idle, geometry.uncoveredTop < 400, !chat.olderDayIDs.isEmpty else {
                return
            }
            keptDistance = geometry.contentSize.height - geometry.uncoveredTop
            chat.loadOlderDays()
        }
        .scrollDismissesKeyboard(.interactively)
        .onTapGesture {
            isComposerFocused.wrappedValue = false
        }
        .onChange(of: requests.pending?.id ?? setup.card?.id) { _, id in
            // The card is below the last message, and the user may be reading
            // older ones.
            if id != nil {
                withAnimation {
                    position.scrollTo(edge: .bottom)
                }
            }
        }
        .overlay {
            if chat.isLoaded, chat.isEmpty, setup.card == nil {
                ContentUnavailableView(
                    "What can I do for you?",
                    systemImage: "iphone.gen3",
                    description: Text("For example, “Open Settings and turn off Wi-Fi.”")
                )
            }
        }
        .safeAreaBar(edge: .bottom) {
            ChatComposer(isFocused: isComposerFocused) {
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

private extension ScrollGeometry {
    /// Where the content comes out from under the bar at the top.
    ///
    /// NOTE: `visibleRect` includes what is under the bars and the keyboard.
    var uncoveredTop: CGFloat {
        contentOffset.y + contentInsets.top
    }
}

#Preview("Empty") {
    @Previewable
    @FocusState
    var isFocused: Bool

    NavigationStack {
        ChatView(isComposerFocused: $isFocused)
    }
    .previewEnvironment()
}

#Preview("Conversation") {
    @Previewable
    @FocusState
    var isFocused: Bool

    NavigationStack {
        ChatView(isComposerFocused: $isFocused)
    }
    .environment(Chat.sample)
    .previewEnvironment()
}

#Preview("Question") {
    @Previewable
    @FocusState
    var isFocused: Bool

    let requests = UserRequestCenter()
    requests.present(UserRequest(.init(text: "Send “See you at 7” to Alex?", choices: ["Send", "Don't Send"])))
    return NavigationStack {
        ChatView(isComposerFocused: $isFocused)
    }
    .environment(Chat.sample)
    .environment(requests)
    .previewEnvironment()
}
