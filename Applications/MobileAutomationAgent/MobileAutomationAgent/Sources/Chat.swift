//
//  Chat.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import Observation
import UIKit
import VoiceSupport

/// The conversation with the agent, which never ends.
@MainActor
@Observable
final class Chat {
    private(set) var days: [ChatDay]

    /// The screenshots of the transcripts, by the ID of the entry.
    private(set) var images: [TurnEntry.ID: UIImage] = [:]

    init(days: [ChatDay] = []) {
        self.days = days
    }

    var isEmpty: Bool {
        days.allSatisfy(\.items.isEmpty)
    }

    // MARK: - Items

    @discardableResult
    func append(_ item: ChatItem) -> ChatItem.ID {
        let index = indexOfToday()
        days[index].items.append(item)
        return item.id
    }

    /// Adds speech of a voice call, or replaces the text of an earlier item.
    /// Returns the ID of the item.
    func updateSpeech(id: ChatItem.ID?, speaker: LiveSpeaker, text: String) -> ChatItem.ID {
        let content: ChatItem.Content = switch speaker {
        case .user: .user(text)
        case .assistant: .reply(text)
        }
        if let id, let (day, index) = indexOfItem(id) {
            days[day].items[index].content = content
            return id
        }
        // What the user says may become the request of the next turn.
        let turnID = speaker == .assistant ? lastTurn?.id : nil
        return append(ChatItem(turnID: turnID, isSpoken: true, content: content))
    }

    func markAsDelivered(_ id: ChatItem.ID, to turnID: ChatTurn.ID? = nil) {
        guard let (day, index) = indexOfItem(id) else {
            return
        }
        days[day].items[index].isPending = false
        if let turnID {
            days[day].items[index].turnID = turnID
        }
    }

    func markMessagesAsDelivered(to turnID: ChatTurn.ID) {
        for day in days.indices {
            for index in days[day].items.indices where days[day].items[index].turnID == turnID {
                days[day].items[index].isPending = false
            }
        }
    }

    func text(of id: ChatItem.ID) -> String? {
        indexOfItem(id).flatMap { days[$0.day].items[$0.index].message?.text }
    }

    private func indexOfItem(_ id: ChatItem.ID) -> (day: Int, index: Int)? {
        for day in days.indices.reversed() {
            if let index = days[day].items.lastIndex(where: { $0.id == id }) {
                return (day, index)
            }
        }
        return nil
    }

    /// A clock that was set back must not change the order.
    private func indexOfToday() -> Int {
        let id = ChatDay.id(for: .now)
        if let last = days.last, last.id >= id {
            return days.count - 1
        }
        days.append(ChatDay(id: id))
        return days.count - 1
    }

    /// The newest messages, which together are not longer than `maxLength`.
    func conversation(maxLength: Int, without ids: [ChatItem.ID] = []) -> ChatPrompt.Conversation {
        var messages: [ChatItem] = []
        var length = 0
        for item in days.reversed().lazy.flatMap({ $0.items.reversed() }) {
            guard !ids.contains(item.id), let line = ChatPrompt.line(for: item) else {
                continue
            }
            length += line.count
            guard length <= maxLength else {
                return ChatPrompt.Conversation(messages: messages, isTruncated: true)
            }
            messages.insert(item, at: 0)
        }
        return ChatPrompt.Conversation(messages: messages)
    }

    // MARK: - Turns

    var lastTurn: ChatTurn? {
        days.last { !$0.turns.isEmpty }?.turns.last
    }

    /// The last turn, and the turns whose work it continues.
    var latestWork: [ChatTurn] {
        var turns: [ChatTurn] = []
        var next = lastTurn
        while let turn = next {
            turns.insert(turn, at: 0)
            next = turn.continuedTurnID.flatMap { self.turn($0) }
        }
        return turns
    }

    func turn(_ id: ChatTurn.ID) -> ChatTurn? {
        for day in days.reversed() {
            if let turn = day.turns.last(where: { $0.id == id }) {
                return turn
            }
        }
        return nil
    }

    func append(_ turn: ChatTurn) {
        let index = indexOfToday()
        days[index].turns.append(turn)
        days[index].items.append(ChatItem(turnID: turn.id, content: .turn))
    }

    func updateTurn(_ id: ChatTurn.ID, _ update: (inout ChatTurn) -> Void) {
        for day in days.indices.reversed() {
            if let index = days[day].turns.lastIndex(where: { $0.id == id }) {
                update(&days[day].turns[index])
                return
            }
        }
    }

    /// Keeps the pill of a turn in progress below the newest message.
    func moveTurnToEnd(_ id: ChatTurn.ID) {
        for day in days.indices {
            if let index = days[day].items.lastIndex(where: { $0.isTurn(id) }) {
                let item = days[day].items.remove(at: index)
                append(item)
                return
            }
        }
    }

    func append(_ content: TurnEntry.Content, image: UIImage? = nil, to id: ChatTurn.ID) {
        let entry = TurnEntry(content: content)
        images[entry.id] = image
        updateTurn(id) { turn in
            turn.entries.append(entry)
        }
    }

    /// Removes a turn that did nothing before another one replaced it. Its
    /// messages stay.
    func discardTurn(_ id: ChatTurn.ID) {
        for day in days.indices {
            days[day].turns.removeAll { $0.id == id }
            days[day].items.removeAll { $0.isTurn(id) }
            for index in days[day].items.indices where days[day].items[index].turnID == id {
                days[day].items[index].turnID = nil
            }
        }
    }

    /// Makes the latest speech of the user the request of a turn.
    func assignSpeech(to id: ChatTurn.ID) {
        guard let day = days.indices.last else {
            return
        }
        for index in days[day].items.indices.reversed() {
            let item = days[day].items[index]
            if case .turn = item.content, item.turnID != id {
                return
            }
            if case .user = item.content, item.turnID == nil {
                days[day].items[index].turnID = id
            }
        }
    }
}
