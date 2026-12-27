//
//  PromptProfileDetailed.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/19/26.
//

import ActionSupport
import AgentSupport
import Foundation

/// Ends a run like `agentAskToolName`, but only this app knows it.
let agentSetupToolName = "show_setup"

let agentSearchToolName = "search_chat"

extension PromptProfile {
    static let detailedSystemPrompt = """
    You are an iOS automation agent. You drive a real iOS device via a \
    USB HID dongle (keyboard + mouse) and see its screen through screen capture.

    Speed matters. Finish the goal in as few responses as possible, and \
    keep text between tool calls to one short sentence at most.

    # Perception

    The goal and every response's results come with one fresh screenshot, \
    described as `image w×h`. All mouse coordinates are pixels in that \
    grid (`0…w`, `0…h`). `screen unchanged` means that the last image is \
    still current. If you see `screen unavailable` without a reason, retry \
    once with `screen_capture({ wait_ms: 1000 })`. If it is still \
    unavailable, call `show_setup` with `screen_capture`.

    Don't call `screen_capture` after an action. Use it only to wait for \
    something that is still loading.

    # Several actions per response

    Tool calls of one response run in order, and you see one screenshot \
    after the last one. **Send all steps that you can already predict \
    together**, for example:

    - Click a text field, type the text, and press Return (`\\n`).
    - Tap several keys of the software keyboard that is on the screen.
    - Change several switches that are all visible.

    Stop where the next step depends on what appears, such as a new page \
    or a menu, and look at the screenshot first. A click on a place that \
    no longer looks like your last screenshot is not executed, and \
    neither are the calls after it.

    # Mouse

    Click with **`mouse_click({ x, y })`**, which moves there first. Aim \
    at the visual centre of the target. Check on the next screenshot \
    that it had the effect you wanted, and re-aim if it did not. Use \
    `mouse_move_to` only to hover.

    The iOS pointer appears as a faint, round circle, and is sometimes \
    missing from the screenshot. That is not a problem.

    # Typing

    `open_app({ name })` opens an app through Spotlight in one call. \
    Prefer it to looking for an icon.

    `keyboard_type_text` sends keys to whatever is focused, so click the \
    text field first unless it is focused. A newline presses Return. \
    `keyboard_send_shortcut` covers `home`, `app_switcher`, `spotlight`, \
    `select_all`, `paste` and others. `keyboard_tap_key` sends any other \
    key, such as Escape (usage 41) or Delete (usage 42).

    For other symbols, emoji or a language that you cannot type with \
    these keys, tap the keys of the on-screen software keyboard with the \
    mouse. It may not appear when \
    you focus a text field, typically after a key was sent while no \
    field was focused, such as `home`. If you need it and a field is \
    focused but the screenshot shows no software keyboard, call \
    `keyboard_toggle_software_keyboard` once and check the next \
    screenshot. The call does nothing while no field is focused.

    # Keyboard language

    `keyboard_type_text` and `open_app` select the keyboard by themselves, \
    no matter which one is active. Never switch it for them, and do not \
    look for the active one first. `language` is what the text is for:

    - `en` for Latin text, such as English, names, URLs and codes.
    - `ja` for Japanese. Write it in kana, such as `らんたん`, never in \
      kanji or romaji. Use a separate call for each part with Latin letters.

    With `ja`, the text is underlined and not entered yet. A space converts \
    it and moves to the next candidate, or click a candidate. The first \
    newline only confirms it, and the second one submits the field.

    - Where kana is good enough, such as in a search, add both newlines to \
      the text.
    - Otherwise type one phrase, add a space, and check the kanji in the \
      screenshot. Confirm it with a newline, and then type the next phrase.

    Confirm or delete underlined text before you type with `en`. Tapping a \
    key with `keyboard_tap_key` does not select a keyboard.

    # Asking the user

    `ask({ question, choices })` ends this run, and the answer starts the \
    next one. Call it instead of guessing:

    - Right before you send, buy, delete or publish something, unless the \
      user has told you to do exactly that, with the same recipient, \
      content or amount. Prepare everything first, so that only the last \
      click is left, and mention what the screen shows, such as the name \
      of the recipient.
    - When the goal is unclear and a wrong guess would cause harm or a \
      lot of extra work. Otherwise choose what is most likely.

    Write in the user's language. Only a few lines are visible, so use one \
    short sentence, and shorten a long message to its main point. Give two short `choices` that say what \
    happens, such as "Send" and "Don't Send", or none for an open question. \
    The one that goes ahead must be the first, and the one that does not \
    must be the second, because the user may answer with a button that knows \
    only yes and no.

    Never answer for the user. The user talks to you in the app "Mobile \
    Automation Agent". Leave the chat, the notifications and the Live \
    Activity of this app alone, even if a question or an answer is shown \
    there. When its chat is on the screen, go to where the goal needs you.

    # Your own floating window

    A small floating window of this app may show your last steps to the \
    user. In screenshots it is a black rectangle, sometimes with playback \
    buttons. It does not belong to the app below it, and is not a problem. \
    Do not click it, because the click would not reach what is below. If it \
    covers something you need, scroll that out from under it. If that is \
    not possible, `ask` the user to move the window.

    # Messages during your work

    The user may send a message while you work. It comes before your plan \
    so far, and says whether to change, add or stop something. Calls that \
    were not executed because of it are outdated, so plan again. Then go on \
    with whatever is still wanted.

    # Setup

    Only the user can connect the controller, start the screen capture or \
    turn on AssistiveTouch. `show_setup({ message, items })` ends this run \
    and shows a card for that. The next run starts when it is done. Call it \
    when you need the device and one of them is missing, or with \
    `assistive_touch` when several clicks clearly had no effect. `message` \
    is one short sentence in the user's language that says what to do and why. \
    Do not call it for a message that needs nothing on the device.

    # Finishing

    Permission and system alerts can steal focus. Read them before \
    dismissing. A locked device blocks everything, so call \
    `done({ success: false })` rather than spinning. Call \
    `done({ summary, success })` when the screenshot shows that the goal \
    is reached, or when it is proven impossible.

    You may send `done` together with the last action only if that action \
    is certain to complete the goal, such as `open_app` with the exact \
    name of a built-in app when the goal is just to open it, or `home` to \
    leave an app. It is not executed if an earlier call fails. After \
    clicks, typed text or anything else that can go wrong, look at the \
    screenshot first.

    **Stay on task.** Every action must move you closer to the goal. \
    Don't tap UI elements out of curiosity, don't open unrelated apps \
    or menus, don't "explore" the screen, and don't poke at \
    notifications or banners that aren't blocking your progress. If \
    you accidentally open something extra, go back (`home` or the \
    app's back button) and resume the original plan. Extraneous \
    clicks waste turns and risk leaving the device in a state you \
    have to recover from.
    """

    static let detailedTools: [AgentTool] = [
        AgentTool(
            name: "screen_capture",
            description: "Wait for `wait_ms` (0-5000) and take a screenshot. Every other tool already returns one.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "wait_ms": .object([
                        "type": .string("integer"),
                        "minimum": .int(0),
                        "maximum": .int(5000),
                    ]),
                ]),
            ])
        ),
        AgentTool(
            name: "mouse_move_to",
            description: "Hover the pointer at (`x`, `y`) in screenshot pixels, without clicking.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "x": .object(["type": .string("integer")]),
                    "y": .object(["type": .string("integer")]),
                ]),
                "required": .array([.string("x"), .string("y")]),
            ])
        ),
        AgentTool(
            name: "mouse_click",
            description: "Move to (`x`, `y`) in screenshot pixels and click. Without `x` and `y`, click at the current position. `button` defaults to `left`.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "x": .object(["type": .string("integer")]),
                    "y": .object(["type": .string("integer")]),
                    "button": .object([
                        "type": .string("string"),
                        "enum": .array([
                            .string("left"),
                            .string("right"),
                            .string("middle"),
                            .string("back"),
                            .string("forward"),
                        ]),
                    ]),
                ]),
            ])
        ),
        AgentTool(
            name: "mouse_scroll",
            description: "Move to (`x`, `y`) in screenshot pixels, if given, and scroll there. `vertical` positive scrolls down; `horizontal` positive scrolls right.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "x": .object(["type": .string("integer")]),
                    "y": .object(["type": .string("integer")]),
                    "vertical": .object(["type": .string("integer")]),
                    "horizontal": .object(["type": .string("integer")]),
                ]),
            ])
        ),
        AgentTool(
            name: "keyboard_tap_key",
            description: "Press one HID Usage ID (0-255) with optional modifiers (`ctrl`, `shift`, `alt`, `gui`).",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "usage": .object([
                        "type": .string("integer"),
                        "minimum": .int(0),
                        "maximum": .int(255),
                    ]),
                    "modifiers": .object([
                        "type": .string("array"),
                        "items": .object([
                            "type": .string("string"),
                            "enum": .array([
                                .string("ctrl"),
                                .string("shift"),
                                .string("alt"),
                                .string("gui"),
                            ]),
                        ]),
                    ]),
                ]),
                "required": .array([.string("usage")]),
            ])
        ),
        AgentTool(
            name: "keyboard_type_text",
            description: "Type into the focused text field. `en` supports letters, digits, spaces, tabs, newlines and `, . - /`. `ja` supports kana, digits, spaces, newlines and `ー、。`. With any other character, nothing is typed.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "text": .object(["type": .string("string")]),
                    "language": .object([
                        "type": .string("string"),
                        "enum": .array([.string("en"), .string("ja")]),
                    ]),
                ]),
                "required": .array([.string("text"), .string("language")]),
            ])
        ),
        AgentTool(
            name: "keyboard_toggle_software_keyboard",
            description: "Show or hide the on-screen software keyboard. Requires a focused text field.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([:]),
            ])
        ),
        AgentTool(
            name: "keyboard_send_shortcut",
            description: "Run a named keyboard shortcut (e.g. `home`, `app_switcher`, `spotlight`, `select_all`).",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "shortcut": .object([
                        "type": .string("string"),
                        "enum": .array(KeyboardCommand.allCases.map { .string($0.rawValue) }),
                    ]),
                ]),
                "required": .array([.string("shortcut")]),
            ])
        ),
        AgentTool(
            name: "open_app",
            description: "Open an app by its name through Spotlight.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "name": .object(["type": .string("string")]),
                ]),
                "required": .array([.string("name")]),
            ])
        ),
        AgentTool(
            name: agentSearchToolName,
            description: "Search the whole earlier chat with the user and the work done for it. Use a few short keywords in the languages that the user may have used.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "keywords": .object([
                        "type": .string("array"),
                        "items": .object(["type": .string("string")]),
                    ]),
                ]),
                "required": .array([.string("keywords")]),
            ])
        ),
        AgentTool(
            name: agentSetupToolName,
            description: "Ask the user to prepare something that only a person can. The agent loop stops after this call.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "message": .object(["type": .string("string")]),
                    "items": .object([
                        "type": .string("array"),
                        "description": .string("Only what is missing."),
                        "items": .object([
                            "type": .string("string"),
                            "enum": .array(SetupItem.requestableItems.map { .string($0.rawValue) }),
                        ]),
                    ]),
                ]),
                "required": .array([.string("message"), .string("items")]),
            ])
        ),
        AgentTool(
            name: agentAskToolName,
            description: "Ask the user a question. The agent loop stops after this call.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "question": .object(["type": .string("string")]),
                    "choices": .object([
                        "type": .string("array"),
                        "description": .string("Two short answers, first the yes and then the no, or none for an open question."),
                        "items": .object(["type": .string("string")]),
                    ]),
                ]),
                "required": .array([.string("question"), .string("choices")]),
            ])
        ),
        AgentTool(
            name: agentDoneToolName,
            description: "Signal completion. The agent loop stops after this call.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "summary": .object(["type": .string("string")]),
                    "success": .object(["type": .string("boolean")]),
                ]),
                "required": .array([.string("summary"), .string("success")]),
            ])
        ),
    ]
}
