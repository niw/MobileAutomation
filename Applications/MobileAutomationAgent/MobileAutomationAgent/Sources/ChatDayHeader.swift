//
//  ChatDayHeader.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

struct ChatDayHeader: View {
    var day: ChatDay

    var body: some View {
        if let date = day.items.first?.date {
            Text(date, format: .dateTime.year().month().day().weekday())
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    ChatDayHeader(day: ChatDay(id: "2026-12-27", items: [ChatItem(content: .user("Hello"))]))
}
