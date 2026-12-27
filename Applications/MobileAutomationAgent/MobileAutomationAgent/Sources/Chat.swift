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
    private static let saveDelay: Duration = .seconds(1)
    /// How many items to read at once at least.
    private static let pageSize = 40

    /// The latest days. The store may have older ones.
    private(set) var days: [ChatDay]

    /// The saved days that are not in `days`, oldest first.
    private(set) var olderDayIDs: [ChatDay.ID] = []

    /// The screenshots of the transcripts, by the ID of the entry. They are not
    /// saved, because they show everything on the screen and are large.
    private(set) var images: [TurnEntry.ID: UIImage] = [:]

    private(set) var memory = ChatMemory()

    /// Changes when a message was deleted, which makes a summary in progress
    /// outdated.
    @ObservationIgnored
    private(set) var generation: Int = 0

    /// `nil` for a chat that is not saved.
    @ObservationIgnored
    private let store: ChatStore?

    /// Whether `days` has the latest saved messages.
    private(set) var isLoaded: Bool

    @ObservationIgnored
    private var isLoadingOlderDays: Bool = false

    @ObservationIgnored
    private var unsavedDayIDs: Set<ChatDay.ID> = []

    @ObservationIgnored
    private var saveTask: Task<Void, Never>?

    /// Keeps the operations of the store in order.
    @ObservationIgnored
    private var storeTask: Task<Void, Never>?

    init(days: [ChatDay] = [], store: ChatStore? = nil) {
        self.days = days
        self.store = store
        isLoaded = store == nil
    }

    var isEmpty: Bool {
        days.allSatisfy(\.items.isEmpty) && olderDayIDs.isEmpty
    }

    // MARK: - Loading

    /// Reads the latest days. Messages may already be added before this returns.
    func load() async {
        guard let store, !isLoaded else {
            return
        }
        let memory = await store.memory ?? ChatMemory()
        var ids = await store.dayIDs
        var loadedDays: [ChatDay] = []
        while let id = ids.last {
            let hasUncoveredMessages = memory.summarizedUntil.map { id >= ChatDay.id(for: $0) } ?? false
            guard loadedDays.map(\.items.count).reduce(0, +) < Self.pageSize || hasUncoveredMessages else {
                break
            }
            ids.removeLast()
            if let day = await store.day(id) {
                loadedDays.insert(Self.restored(day), at: 0)
            }
        }
        self.memory = memory
        olderDayIDs = ids
        for day in days {
            if let index = loadedDays.firstIndex(where: { $0.id == day.id }) {
                loadedDays[index].items += day.items
                loadedDays[index].turns += day.turns
            } else {
                loadedDays.append(day)
            }
        }
        days = loadedDays
        isLoaded = true
        if !unsavedDayIDs.isEmpty {
            scheduleSave()
        }
    }

    func loadOlderDays() {
        guard let store, isLoaded, !isLoadingOlderDays, !olderDayIDs.isEmpty else {
            return
        }
        isLoadingOlderDays = true
        Task {
            defer {
                isLoadingOlderDays = false
            }
            let generation = generation
            var ids = olderDayIDs
            var loadedDays: [ChatDay] = []
            while let id = ids.last, loadedDays.map(\.items.count).reduce(0, +) < Self.pageSize {
                ids.removeLast()
                if let day = await store.day(id) {
                    loadedDays.insert(Self.restored(day), at: 0)
                }
            }
            guard generation == self.generation else {
                return
            }
            olderDayIDs = ids
            days.insert(contentsOf: loadedDays, at: 0)
        }
    }

    /// Nothing goes on after the app has ended.
    private static func restored(_ day: ChatDay) -> ChatDay {
        var day = day
        for index in day.items.indices {
            day.items[index].isPending = false
        }
        for index in day.turns.indices where day.turns[index].state == .running {
            day.turns[index].state = .stopped
            day.turns[index].outcome = "The app ended during this work. The last action may be incomplete."
        }
        return day
    }

    // MARK: - Saving

    private func change(_ day: Int, _ change: (inout ChatDay) -> Void) {
        change(&days[day])
        unsavedDayIDs.insert(days[day].id)
        scheduleSave()
    }

    private func scheduleSave() {
        guard store != nil, saveTask == nil else {
            return
        }
        saveTask = Task {
            try? await Task.sleep(for: Self.saveDelay)
            saveTask = nil
            saveNow()
        }
    }

    private func saveNow() {
        // The saved part of the day would be lost otherwise.
        guard isLoaded else {
            return
        }
        let unsavedDays = days.filter { unsavedDayIDs.contains($0.id) }
        unsavedDayIDs = []
        guard !unsavedDays.isEmpty else {
            return
        }
        enqueue { store in
            for day in unsavedDays {
                await store.save(day)
            }
        }
    }

    /// Returns when everything is saved.
    func flush() async {
        saveNow()
        await storeTask?.value
    }

    private func enqueue(_ operation: @escaping @Sendable (ChatStore) async -> Void) {
        guard let store else {
            return
        }
        let previousTask = storeTask
        storeTask = Task {
            await previousTask?.value
            await operation(store)
        }
    }

    // MARK: - Items

    @discardableResult
    func append(_ item: ChatItem) -> ChatItem.ID {
        change(indexOfToday()) { day in
            day.items.append(item)
        }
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
            change(day) { day in
                day.items[index].content = content
            }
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
        change(day) { day in
            day.items[index].isPending = false
            if let turnID {
                day.items[index].turnID = turnID
            }
        }
    }

    func markMessagesAsDelivered(to turnID: ChatTurn.ID) {
        for day in days.indices where days[day].items.contains(where: { $0.turnID == turnID && $0.isPending }) {
            change(day) { day in
                for index in day.items.indices where day.items[index].turnID == turnID {
                    day.items[index].isPending = false
                }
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

    // MARK: - Memory

    /// The summary, and the newest messages after it, which together are not
    /// longer than `maxLength`.
    func conversation(maxLength: Int, without ids: [ChatItem.ID] = []) -> ChatPrompt.Conversation {
        var conversation = ChatPrompt.Conversation(summary: memory.summary)
        var length = 0
        for item in days.reversed().lazy.flatMap({ $0.items.reversed() }) {
            guard !memory.covers(item) else {
                return conversation
            }
            guard !ids.contains(item.id), let line = ChatPrompt.line(for: item) else {
                continue
            }
            length += line.count
            guard length <= maxLength else {
                conversation.isTruncated = true
                return conversation
            }
            conversation.messages.insert(item, at: 0)
        }
        conversation.isTruncated = memory.summarizedUntil == nil && !olderDayIDs.isEmpty
        return conversation
    }

    /// All messages that the summary does not cover, oldest first.
    func messagesWithoutSummary() async -> [ChatItem] {
        await flush()
        return await store?.messages(notCoveredBy: memory) ?? []
    }

    /// Returns `false` if a message was deleted since `generation`.
    func updateMemory(_ memory: ChatMemory, generation: Int) -> Bool {
        guard generation == self.generation else {
            return false
        }
        self.memory = memory
        enqueue { store in
            await store.save(memory)
        }
        return true
    }

    /// Returns the parts of the chat with `keywords`, for the model.
    func search(for keywords: [String]) async -> String {
        await flush()
        let turnID = lastTurn?.state == .running ? lastTurn?.id : nil
        return await store?.search(for: keywords, without: turnID) ?? ""
    }

    // MARK: - Deleting

    /// Deletes the item, and everything else of its turn.
    func delete(_ item: ChatItem) {
        func isDeleted(_ other: ChatItem) -> Bool {
            other.id == item.id || (item.turnID != nil && other.turnID == item.turnID)
        }
        generation += 1
        var isSummarized = false
        for index in days.indices where days[index].items.contains(where: isDeleted) {
            isSummarized = isSummarized || days[index].items.contains { isDeleted($0) && memory.covers($0) }
            change(index) { day in
                day.items.removeAll(where: isDeleted)
            }
        }
        for index in days.indices where days[index].turns.contains(where: { $0.id == item.turnID }) {
            for entry in days[index].turns.filter({ $0.id == item.turnID }).flatMap(\.entries) {
                images[entry.id] = nil
            }
            change(index) { day in
                day.turns.removeAll { $0.id == item.turnID }
            }
        }
        saveNow()
        days.removeAll(where: \.items.isEmpty)
        if isSummarized {
            // The summary may tell what the user wants to be gone.
            _ = updateMemory(ChatMemory(), generation: generation)
        }
    }

    func deleteAll() {
        generation += 1
        days = []
        olderDayIDs = []
        images = [:]
        memory = ChatMemory()
        unsavedDayIDs = []
        enqueue { store in
            await store.deleteAll()
        }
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
        change(indexOfToday()) { day in
            day.turns.append(turn)
            day.items.append(ChatItem(turnID: turn.id, content: .turn))
        }
    }

    func updateTurn(_ id: ChatTurn.ID, _ update: (inout ChatTurn) -> Void) {
        for index in days.indices.reversed() {
            if let turn = days[index].turns.lastIndex(where: { $0.id == id }) {
                change(index) { day in
                    update(&day.turns[turn])
                }
                return
            }
        }
    }

    /// Keeps the pill of a turn in progress below the newest message.
    func moveTurnToEnd(_ id: ChatTurn.ID) {
        guard let turn = turn(id) else {
            return
        }
        removeTurn(id)
        append(turn)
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
        removeTurn(id)
        for index in days.indices where days[index].items.contains(where: { $0.turnID == id }) {
            change(index) { day in
                for item in day.items.indices where day.items[item].turnID == id {
                    day.items[item].turnID = nil
                }
            }
        }
    }

    private func removeTurn(_ id: ChatTurn.ID) {
        for index in days.indices where days[index].turns.contains(where: { $0.id == id }) {
            change(index) { day in
                day.turns.removeAll { $0.id == id }
                day.items.removeAll { $0.isTurn(id) }
            }
        }
    }

    /// Makes the latest speech of the user the request of a turn.
    func assignSpeech(to id: ChatTurn.ID) {
        guard let day = days.indices.last else {
            return
        }
        change(day) { day in
            for index in day.items.indices.reversed() {
                let item = day.items[index]
                if case .turn = item.content, item.turnID != id {
                    return
                }
                if case .user = item.content, item.turnID == nil {
                    day.items[index].turnID = id
                }
            }
        }
    }
}
