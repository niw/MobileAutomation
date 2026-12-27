//
//  ChatItem.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation

/// Something that the chat shows.
struct ChatItem: Identifiable, Codable {
    enum Content: Codable {
        case user(String)
        case reply(String)
        /// The turn with `turnID`.
        case turn
        case error(String)
    }

    var id: UUID = .init()
    var date: Date = .now
    /// The turn that this belongs to, if any.
    var turnID: ChatTurn.ID?
    var isSpoken: Bool = false
    /// Whether the model does not know this message yet.
    var isPending: Bool = false
    var content: Content

    /// Whether this is the pill of the turn with this ID.
    func isTurn(_ id: ChatTurn.ID) -> Bool {
        if case .turn = content {
            return turnID == id
        }
        return false
    }

    /// What this adds to the conversation. `nil` for everything else.
    var message: (speaker: String, text: String)? {
        switch content {
        case .user(let text):
            ("User", text)
        case .reply(let text):
            ("You", text)
        case .turn, .error:
            nil
        }
    }
}
