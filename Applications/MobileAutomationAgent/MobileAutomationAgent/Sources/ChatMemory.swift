//
//  ChatMemory.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation

/// What the model knows about the messages that are too old to send again.
struct ChatMemory: Codable {
    var summary: String = ""
    /// The date of the last message that `summary` covers.
    var summarizedUntil: Date?

    func covers(_ item: ChatItem) -> Bool {
        summarizedUntil.map { item.date <= $0 } ?? false
    }
}
