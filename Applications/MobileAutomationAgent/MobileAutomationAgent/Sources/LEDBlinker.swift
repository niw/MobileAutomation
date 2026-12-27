//
//  LEDBlinker.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/21/26.
//

import Foundation
import MobileAutomationSupport
import Synchronization

/// Toggles the dongle LED between on/off on each call to `advance()` so the
/// physical light gives a visible heartbeat as the agent sends HID events.
final class LEDBlinker: Sendable {
    private struct State {
        var client: Client?
        var isOn = false
    }

    private let state = Mutex(State())

    /// The connected dongle, if any.
    var client: Client? {
        get {
            state.withLock { $0.client }
        }
        set {
            state.withLock { $0.client = newValue }
            turnOff()
        }
    }

    func advance() {
        state.withLock { state in
            state.isOn.toggle()
            try? state.client?.setLED(state.isOn ? .on : .off)
        }
    }

    func turnOff() {
        state.withLock { state in
            state.isOn = false
            try? state.client?.setLED(.off)
        }
    }
}
