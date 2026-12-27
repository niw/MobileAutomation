//
//  TranscriptView.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/19/26.
//

import Foundation
import SwiftUI

/// The details of one turn.
struct TranscriptView: View {
    var turnID: ChatTurn.ID

    @Environment(Chat.self)
    private var chat

    var body: some View {
        List {
            ForEach(chat.turn(turnID)?.entries ?? []) { entry in
                TranscriptRow(entry: entry, image: chat.images[entry.id])
            }
        }
        .listStyle(.plain)
        .defaultScrollAnchor(isRunning ? .bottom : .top)
        .navigationTitle("Transcript")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var isRunning: Bool {
        chat.turn(turnID)?.state == .running
    }
}

#Preview {
    let chat = Chat.sample
    NavigationStack {
        TranscriptView(turnID: chat.days[0].turns[0].id)
    }
    .environment(chat)
}
