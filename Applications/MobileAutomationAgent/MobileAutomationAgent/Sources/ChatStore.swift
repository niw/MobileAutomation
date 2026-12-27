//
//  ChatStore.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import os

/// Keeps the chat in one file for each day, and one for the memory.
///
/// NOTE: The transcripts have text that the agent typed, which may be private.
/// The files are therefore not in backups. The agent works while the device is
/// locked, so they can't be protected more than until the first unlock.
final actor ChatStore {
    private struct File<Content: Codable>: Codable {
        var version: Int = ChatStore.version
        var content: Content
    }

    private static let version = 1
    private static let memoryName = "memory"
    private static let logger = Logger(subsystem: "at.niw.MobileAutomationAgent", category: "ChatStore")

    private let directory: URL

    init(directory: URL = .applicationSupportDirectory.appending(path: "Chat", directoryHint: .isDirectory)) {
        self.directory = directory
    }

    /// The IDs of the saved days, oldest first.
    var dayIDs: [ChatDay.ID] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.pathExtension == "json" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .filter { $0 != Self.memoryName }
            .sorted()
    }

    func day(_ id: ChatDay.ID) -> ChatDay? {
        read(ChatDay.self, name: id)
    }

    func save(_ day: ChatDay) {
        if day.items.isEmpty {
            try? FileManager.default.removeItem(at: url(for: day.id))
        } else {
            write(day, name: day.id)
        }
    }

    var memory: ChatMemory? {
        read(ChatMemory.self, name: Self.memoryName)
    }

    func save(_ memory: ChatMemory) {
        write(memory, name: Self.memoryName)
    }

    func deleteAll() {
        do {
            try FileManager.default.removeItem(at: directory)
        } catch CocoaError.fileNoSuchFile {
            // Nothing was saved.
        } catch {
            Self.logger.error("Can't delete the chat: \(error)")
        }
    }

    // MARK: - Messages

    /// The messages that `memory` does not cover, oldest first.
    func messages(notCoveredBy memory: ChatMemory) -> [ChatItem] {
        let firstID = memory.summarizedUntil.map { ChatDay.id(for: $0) } ?? ""
        return dayIDs
            .filter { $0 >= firstID }
            .compactMap { day($0) }
            .flatMap(\.items)
            .filter { $0.message != nil && !memory.covers($0) }
    }

    func search(for keywords: [String], without turnID: ChatTurn.ID?) -> String {
        var search = ChatSearch(keywords: keywords, excludedTurnID: turnID)
        for id in dayIDs.reversed() {
            if let day = day(id) {
                search.add(day)
            }
        }
        return search.result
    }

    // MARK: - Files

    private func url(for name: String) -> URL {
        directory.appending(path: "\(name).json", directoryHint: .notDirectory)
    }

    private func read<Content: Codable>(_ type: Content.Type, name: String) -> Content? {
        let url = url(for: name)
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }
        do {
            let file = try JSONDecoder().decode(File<Content>.self, from: data)
            return file.content
        } catch {
            Self.logger.error("Can't read \(name): \(error)")
            // Otherwise the next message of the same day would overwrite it.
            let backupURL = url.appendingPathExtension("unreadable")
            try? FileManager.default.moveItem(at: url, to: backupURL)
            return nil
        }
    }

    private func write(_ content: some Codable, name: String) {
        do {
            try createDirectory()
            let data = try JSONEncoder().encode(File(content: content))
            try data.write(
                to: url(for: name),
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            )
        } catch {
            Self.logger.error("Can't save \(name): \(error)")
        }
    }

    private func createDirectory() throws {
        guard !FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else {
            return
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}
