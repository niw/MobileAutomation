//
//  ChatDay.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation

/// The part of the chat that began on one day.
struct ChatDay: Identifiable, Codable {
    /// The date in the form `2026-12-27`, which also sorts the days.
    var id: String
    var items: [ChatItem] = []
    var turns: [ChatTurn] = []

    static func id(for date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }
}
