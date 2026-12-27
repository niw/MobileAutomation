//
//  PreviewChat.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import AgentSupport
import Foundation

extension Chat {
    static var sample: Chat {
        let finishedTurn = ChatTurn(
            request: "Turn off Wi-Fi",
            startDate: .now - 60,
            endDate: .now - 39,
            state: .succeeded,
            entries: sampleEntries,
            outcome: "Wi-Fi is off."
        )
        let runningTurn = ChatTurn(
            request: "And Bluetooth",
            entries: [TurnEntry(content: .assistantText("Opening Settings."))]
        )
        return Chat(days: [
            ChatDay(
                id: ChatDay.id(for: .now),
                items: [
                    ChatItem(turnID: finishedTurn.id, content: .user("Turn off Wi-Fi")),
                    ChatItem(turnID: finishedTurn.id, content: .turn),
                    ChatItem(turnID: finishedTurn.id, content: .reply("Wi-Fi is off.")),
                    ChatItem(turnID: runningTurn.id, isSpoken: true, content: .user("And Bluetooth")),
                    ChatItem(turnID: runningTurn.id, content: .turn),
                ],
                turns: [finishedTurn, runningTurn]
            ),
        ])
    }

    private static var sampleEntries: [TurnEntry] {
        let contents: [TurnEntry.Content] = [
            .message("Turn off Wi-Fi"),
            .assistantText("Opening Settings at (100, 400)."),
            .toolUse(id: "1", name: "mouse_click", input: .object(["x": .int(100), "y": .int(400)])),
            .toolResult(id: "1", name: "mouse_click", content: "clicked left at (100, 400)", isError: false),
            .observation(content: "image 642×1389", isError: false, hasImage: true),
            .finished(summary: "Wi-Fi is off.", success: true, stopReason: "endTurn"),
        ]
        return contents.map { TurnEntry(content: $0) }
    }
}
