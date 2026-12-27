//
//  ChatPrompt.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation

/// The goal of a run, which has everything that the model needs to know from
/// before the latest message.
struct ChatPrompt {
    private static let maxActions = 40

    /// What the user said, or what happened instead.
    var message: String
    /// What `message` responds to, if anything.
    var request: UserRequest?
    var isSpoken: Bool = false
    var date: Date = .now
    /// The state of the controller and the screen capture.
    var setup: String
    var conversation: Conversation
    /// The turns of the latest work, from the first to the last one.
    var previousTurns: [ChatTurn]

    struct Conversation {
        /// What came before `messages`.
        var summary: String = ""
        var messages: [ChatItem] = []
        /// Whether `messages` starts later than the chat.
        var isTruncated: Bool = false
    }

    var goal: String {
        var sections = [isSpoken ? Self.spokenInstructions : Self.typedInstructions]
        sections.append("# Now\n\nTime: \(Self.format(date))\n\(setup)")
        if !conversation.summary.isEmpty {
            sections.append("# Summary of the older conversation\n\n\(conversation.summary)")
        }
        if !conversation.messages.isEmpty {
            var lines = conversation.messages.compactMap(Self.line)
            if conversation.isTruncated {
                lines.insert("(Older messages are left out. Use `search_chat` to find them.)", at: 0)
            }
            sections.append("# Conversation\n\n\(lines.joined(separator: "\n"))")
        }
        if let work = previousWork {
            sections.append("# Previous work\n\n\(work)")
        }
        if let request {
            sections.append(
                """
                # Latest message

                You asked: \(request.text)
                The user answered: \(message)

                If this is an answer, continue the previous work from the \
                current screenshot. If it is to stop or declines what you asked \
                for, do nothing more and call `done`.
                """
            )
        } else {
            sections.append("# Latest message\n\n\(message)")
        }
        return sections.joined(separator: "\n\n")
    }

    private var previousWork: String? {
        guard let first = previousTurns.first, let last = previousTurns.last else {
            return nil
        }
        var lines = ["Request: \(first.request)"]
        let actions = previousTurns.flatMap(\.actions)
        if !actions.isEmpty {
            lines.append("Actions already sent:")
            lines += actions.suffix(Self.maxActions).map { "- \($0)" }
        }
        if let outcome = last.outcome {
            lines.append("Outcome: \(outcome)")
        }
        return lines.joined(separator: "\n")
    }

    static func line(for item: ChatItem) -> String? {
        item.message.map { message in
            let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return "[\(format(item.date))] \(message.speaker): \(text)"
        }
    }

    private static func format(_ date: Date) -> String {
        date.formatted(
            Date.VerbatimFormatStyle(
                format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                timeZone: .current,
                calendar: .init(identifier: .gregorian)
            )
        )
    }

    // MARK: - Instructions

    private static let commonInstructions = """
    - Earlier conversation and work only explain what the latest message refers \
    to. It may be about something else, especially after a long time. Never \
    repeat actions that were already sent. Check the screenshot for their effect.
    - If it refers to something that is not here, call `search_chat` first. \
    Never guess.
    - If the message is to stop or cancel, do nothing more and call `done`.
    - If the message needs nothing on the device, answer it in plain text without \
    any tool. If the screenshot already answers it, call `done` right away.
    """

    private static let typedInstructions = """
    The user talks to you in a chat. Carry out the latest message below.

    \(commonInstructions)
    - The summary of `done` is your reply in the chat. Write it in the user's \
    language, with the answer itself.
    """

    private static let spokenInstructions = """
    The user talks to you through a voice assistant. Carry out the latest \
    message below.

    - The text is a speech transcript. It may contain mistakes, unfinished \
    phrases and later corrections.
    \(commonInstructions)
    - If the message is unclear, call `ask`.
    - Speech is easy to mishear. Before you send, buy, delete or publish \
    something, always call `ask`, unless the user has already agreed to that \
    same question.
    - Your answer, the summary of `done` and the question of `ask` are spoken to \
    the user. Write one or two short sentences in the user's language, with the \
    answer itself.
    """
}
