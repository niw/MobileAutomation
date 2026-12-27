//
//  AgentTools.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/18/26.
//

import ActionSupport
import AgentSupport
import CoreGraphics
import Foundation
import MobileAutomationSupport

/// Sends the input of each tool call, and takes one screenshot after all calls
/// of a response.
///
/// NOTE: iOS treats a HID key event as attaching the hardware keyboard, which
/// hides the software keyboard, and Eject toggles between attached and
/// detached. Eject is tapped once after a run of keys, where the state is known
/// to be attached, so that the software keyboard stays usable. iOS ignores
/// Eject while no text field is focused, which this app cannot detect. The
/// model recovers with `keyboard_toggle_software_keyboard`.
final actor AgentToolDispatcher: ToolDispatcher {
    private enum InputKind {
        case pointer
        case keys
    }

    private enum TypingLanguage: String {
        case english = "en"
        case japanese = "ja"

        /// The keys 英数 and かな of a Japanese keyboard.
        var keyUsage: UInt8 {
            switch self {
            case .english: 0x91
            case .japanese: 0x90
            }
        }
    }

    private struct InputError: Error, CustomStringConvertible {
        var description: String
    }

    static let keyHoldDelay: Duration = .milliseconds(30)
    /// Lets iOS move the pointer onto the target before the button goes down.
    static let pointerMoveDelay: Duration = .milliseconds(50)

    /// Slower than the board allows, because an input method that converts the
    /// text, such as Japanese, may not keep up.
    static let typingDelay: Duration = .milliseconds(40)
    private static let languageDelay: Duration = .milliseconds(100)
    private static let jpegQuality = 0.8

    private static let missingControllerMessage = "Not executed, because the controller is not connected. Call `show_setup`."
    private static let missingCaptureMessage = "screen unavailable, because the screen capture is off. Call `show_setup`."

    private let device: AgentDevice
    private let ledBlinker: LEDBlinker

    /// The controller at the start of the current call.
    private var client: Client?

    /// The last input that the screen may still be reacting to.
    private var pendingInput: (kind: InputKind, time: ContinuousClock.Instant)?
    private var needsEject = false
    private var pointer: CGPoint?

    /// What the model saw last, and where the pointer was at that time.
    private var seenScreen: ScreenBitmap?
    private var seenPointer: CGPoint?

    private var isClosed = false
    private var activeCalls = 0
    private var closeWaiters: [CheckedContinuation<Void, Never>] = []

    init(
        device: AgentDevice,
        ledBlinker: LEDBlinker
    ) {
        self.device = device
        self.ledBlinker = ledBlinker
    }

    /// Returns when the input of a stopped run is complete, after which this
    /// sends nothing anymore. Another run can then use the device.
    func close() async {
        isClosed = true
        while activeCalls > 0 {
            await withCheckedContinuation { continuation in
                closeWaiters.append(continuation)
            }
        }
        try? await ejectIfNeeded()
    }

    private func endCall() {
        activeCalls -= 1
        guard activeCalls == 0 else {
            return
        }
        for waiter in closeWaiters {
            waiter.resume()
        }
        closeWaiters.removeAll()
    }

    func dispatch(name: String, input: JSONValue) async -> ToolOutput {
        guard !isClosed else {
            return .error("stopped")
        }
        activeCalls += 1
        defer {
            endCall()
        }
        guard input.objectValue != nil else {
            return .error("invalid arguments")
        }
        await updateController()
        if name == agentSearchToolName {
            return await searchChat(input)
        }
        if name == agentSetupToolName {
            return await showSetup(input)
        }
        do {
            return try await .ok(run(name: name, input: input))
        } catch {
            return .error("\(error)")
        }
    }

    private func searchChat(_ input: JSONValue) async -> ToolOutput {
        let keywords = (input["keywords"]?.arrayValue ?? []).compactMap(\.stringValue)
        guard !keywords.isEmpty else {
            return .error("Not searched, because `keywords` is missing.")
        }
        return await .ok(device.searchChat(keywords))
    }

    /// Only checks the call. The request appears after the run has ended.
    private func showSetup(_ input: JSONValue) async -> ToolOutput {
        guard let items = UserRequest(setupInput: input)?.setupItems else {
            return .error("Not shown, because `message` or `items` is missing.")
        }
        let isCapturing = await device.isCapturing()
        let isReady = items.allSatisfy { item in
            switch item {
            case .controller: client != nil
            case .screenCapture: isCapturing
            case .apiKey, .assistiveTouch: false
            }
        }
        guard !isReady else {
            return .error("Not shown, because all of this is ready. Go on without it.")
        }
        return ToolOutput(content: "shown", endsRun: true)
    }

    private func updateController() async {
        let client = await device.controller()
        guard client !== self.client else {
            return
        }
        self.client = client
        ledBlinker.client = client
        // Another controller has sent no keys yet.
        needsEject = false
    }

    private func connectedController() throws -> Client {
        guard let client else {
            throw InputError(description: Self.missingControllerMessage)
        }
        return client
    }

    func observe() async -> ToolOutput {
        guard !isClosed else {
            return .error("stopped")
        }
        activeCalls += 1
        defer {
            endCall()
        }
        try? await ejectIfNeeded()
        await settle()
        guard let screen = await device.captureScreen() else {
            return await .error(device.isCapturing() ? "screen unavailable" : Self.missingCaptureMessage)
        }
        let isUnchanged = screen == seenScreen
        seenScreen = screen
        seenPointer = pointer
        let size = "\(screen.width)×\(screen.height)"
        if isUnchanged {
            return .ok("screen unchanged since the last image (\(size))")
        }
        guard let data = screen.jpegData(quality: Self.jpegQuality) else {
            return .error("screen unavailable")
        }
        return .ok("image \(size)", image: ToolOutputImage(data: data, mediaType: "image/jpeg"))
    }

    private func run(name: String, input: JSONValue) async throws -> String {
        if name == "screen_capture" {
            let milliseconds = min(max(input["wait_ms"]?.intValue ?? 0, 0), 5000)
            try await Task.sleep(for: .milliseconds(milliseconds))
            return "captured"
        }

        let client = try connectedController()
        switch name {
        case "mouse_move_to":
            guard let target = try target(from: input) else {
                throw InputError(description: "missing `x` and `y`")
            }
            try await preparePointer(for: nil)
            try move(to: target)
            return "moved to \(Self.describe(target))"

        case "mouse_click":
            let raw = input["button"]?.stringValue ?? "left"
            guard let button = Self.button(named: raw) else {
                throw InputError(description: "unknown button: \(raw)")
            }
            let target = try target(from: input)
            try await preparePointer(for: target ?? pointer)
            if let target {
                try move(to: target)
                try await Task.sleep(for: Self.pointerMoveDelay)
            }
            try Task.checkCancellation()
            ledBlinker.advance()
            try client.absoluteMouseButton(button, pressed: true)
            // Always releases, so that a stopped run leaves no button down.
            try? await Task.sleep(for: Self.keyHoldDelay)
            try client.absoluteMouseButton(button, pressed: false)
            didSend(.pointer)
            return "clicked \(raw)" + (pointer.map { " at \(Self.describe($0))" } ?? "")

        case "mouse_scroll":
            let vertical = input["vertical"]?.intValue ?? 0
            let horizontal = input["horizontal"]?.intValue ?? 0
            let target = try target(from: input)
            try await preparePointer(for: nil)
            if let target {
                try move(to: target)
                try await Task.sleep(for: Self.pointerMoveDelay)
            }
            ledBlinker.advance()
            try await client.scrollAbsoluteMouse(vertical: vertical, horizontal: horizontal)
            didSend(.pointer)
            return "scrolled v=\(vertical) h=\(horizontal)"

        case "keyboard_tap_key":
            guard let usage = input["usage"]?.intValue.flatMap(UInt8.init(exactly:)) else {
                throw InputError(description: "missing or out-of-range `usage`")
            }
            try await prepareKeys()
            try await tapKey(usage: usage, modifiers: Self.modifiers(from: input["modifiers"]))
            return "key \(String(format: "0x%02X", usage)) pressed"

        case "keyboard_type_text":
            guard let text = input["text"]?.stringValue else {
                throw InputError(description: "missing `text`")
            }
            guard let language = (input["language"]?.stringValue).flatMap(TypingLanguage.init) else {
                throw InputError(description: "missing or unknown `language`")
            }
            let keys = try await keys(for: text, in: language)
            try await prepareKeys()
            try await select(language)
            try await type(keys)
            return "typed \(text.count) chars"

        case "keyboard_toggle_software_keyboard":
            try await prepareKeys()
            if needsEject {
                try await ejectIfNeeded()
            } else {
                ledBlinker.advance()
                try await client.tapEjectKey()
                didSend(.pointer)
            }
            return "software keyboard toggled"

        case "keyboard_send_shortcut":
            let raw = input["shortcut"]?.stringValue ?? ""
            guard let shortcut = KeyboardCommand(rawValue: raw) else {
                throw InputError(description: "unknown shortcut: \(raw)")
            }
            try await prepareKeys()
            try await send(shortcut)
            return "shortcut \(raw) sent"

        case "open_app":
            guard let name = input["name"]?.stringValue, !name.isEmpty else {
                throw InputError(description: "missing `name`")
            }
            try Self.validate(name)
            try await prepareKeys()
            try await send(.spotlight)
            await settle()
            try await select(.english)
            try await type(name)
            await settle()
            try await tapKey(usage: Self.returnUsage, modifiers: [])
            return "opened the top Spotlight result for \(name)"

        default:
            throw InputError(description: "unknown tool: \(name)")
        }
    }

    // MARK: - Input

    private static let returnUsage: UInt8 = 0x28

    private func didSend(_ kind: InputKind) {
        pendingInput = (kind, .now)
        if kind == .keys {
            needsEject = true
        }
    }

    private func settle() async {
        guard let pendingInput else {
            return
        }
        await device.settleScreen(pendingInput.time)
        self.pendingInput = nil
    }

    private func ejectIfNeeded() async throws {
        guard needsEject else {
            return
        }
        needsEject = false
        try await connectedController().tapEjectKey()
        pendingInput = (.keys, .now)
    }

    /// Lets the screen react to the earlier input of the same response, and
    /// makes sure that the model's coordinates still point at what it saw.
    private func preparePointer(for target: CGPoint?) async throws {
        try await ejectIfNeeded()
        guard pendingInput != nil else {
            return
        }
        await settle()
        guard let target else {
            return
        }
        guard let seenScreen,
              let screen = await device.captureScreen(),
              screen.matches(
                  seenScreen,
                  around: target,
                  ignoring: [pointer, seenPointer].compactMap(\.self)
              )
        else {
            throw InputError(
                description: "Not executed, because the screen changed at \(Self.describe(target)). Look at the screenshot and plan again."
            )
        }
    }

    /// A click may still be moving the focus. Consecutive keys need no wait.
    private func prepareKeys() async throws {
        if pendingInput?.kind == .pointer {
            await settle()
        }
        try Task.checkCancellation()
    }

    private func move(to target: CGPoint) throws {
        guard let seenScreen else {
            throw InputError(description: "screen unavailable")
        }
        // `target` is in screenshot pixels. The absolute mouse range covers the
        // full screen on each axis.
        let maxValue = Double(absoluteMouseLogicalMax)
        let client = try connectedController()
        ledBlinker.advance()
        try client.moveAbsoluteMouse(
            x: Int((target.x / Double(seenScreen.width) * maxValue).rounded()),
            y: Int((target.y / Double(seenScreen.height) * maxValue).rounded())
        )
        pointer = target
        didSend(.pointer)
    }

    private func tapKey(usage: UInt8, modifiers: KeyboardModifier) async throws {
        let client = try connectedController()
        ledBlinker.advance()
        if !modifiers.isEmpty {
            try client.setModifiers(modifiers)
        }
        try client.pressKey(usage: usage)
        // Always releases, so that a stopped run leaves no key down.
        try? await Task.sleep(for: Self.keyHoldDelay)
        try client.releaseKey(usage: usage)
        if !modifiers.isEmpty {
            try client.setModifiers([])
        }
        // The firmware sends only its current state on each USB poll, so an
        // immediate next key would merge with this release.
        try await Task.sleep(for: Self.keyHoldDelay)
        didSend(.keys)
    }

    private func send(_ shortcut: KeyboardCommand) async throws {
        let (usage, modifiers) = shortcut.keyEvent
        try await tapKey(usage: usage, modifiers: modifiers)
    }

    private func keys(for text: String, in language: TypingLanguage) async throws -> String {
        guard language == .japanese else {
            try Self.validate(text)
            return text
        }
        guard await device.hasJapaneseKeyboard() else {
            throw InputError(description: "Nothing typed. The user has no Japanese keyboard in the settings of iOS.")
        }
        do {
            return try Romaji.romaji(for: text)
        } catch let error as Romaji.UnsupportedCharactersError {
            throw InputError(
                description: "Nothing typed. Write Japanese in kana only, and Latin text in a separate call. Not supported: \(error.characters)"
            )
        }
    }

    /// Selects the keyboard, no matter which one is active. iOS does not tell
    /// which one it is while another app is in front.
    private func select(_ language: TypingLanguage) async throws {
        guard await device.hasJapaneseKeyboard() else {
            return
        }
        try await tapKey(usage: language.keyUsage, modifiers: [])
        try await Task.sleep(for: Self.languageDelay)
    }

    private func type(_ text: String) async throws {
        ledBlinker.advance()
        try await connectedController().type(text, perKeyDelay: Self.typingDelay)
        didSend(.keys)
    }

    // MARK: - Arguments

    private func target(from input: JSONValue) throws -> CGPoint? {
        switch (input["x"]?.doubleValue, input["y"]?.doubleValue) {
        case (nil, nil):
            return nil
        case (let x?, let y?):
            guard let seenScreen else {
                throw InputError(description: "screen unavailable")
            }
            guard (0 ... Double(seenScreen.width)).contains(x),
                  (0 ... Double(seenScreen.height)).contains(y)
            else {
                throw InputError(
                    description: "coordinates are outside the \(seenScreen.width)×\(seenScreen.height) image"
                )
            }
            return CGPoint(x: x, y: y)
        default:
            throw InputError(description: "`x` and `y` must be given together")
        }
    }

    private static func validate(_ text: String) throws {
        let unsupported = text.filter { !Client.canType($0) }
        guard unsupported.isEmpty else {
            throw InputError(
                description: "Nothing typed. The keyboard cannot send: \(unsupported). Tap these on the software keyboard."
            )
        }
    }

    private static func describe(_ point: CGPoint) -> String {
        "(\(Int(point.x)), \(Int(point.y)))"
    }

    private static func button(named name: String) -> MouseButton? {
        switch name {
        case "left": .left
        case "right": .right
        case "middle": .middle
        case "back": .back
        case "forward": .forward
        default: nil
        }
    }

    private static func modifiers(from input: JSONValue?) -> KeyboardModifier {
        var modifiers: KeyboardModifier = []
        for item in input?.arrayValue ?? [] {
            switch item.stringValue {
            case "ctrl":
                modifiers.insert(.leftControl)
            case "shift":
                modifiers.insert(.leftShift)
            case "alt", "option":
                modifiers.insert(.leftAlt)
            case "gui", "cmd", "command":
                modifiers.insert(.leftGUI)
            default:
                break
            }
        }
        return modifiers
    }
}
