//
//  KeyboardTestSection.swift
//  MobileAutomationClient
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import Foundation
import SwiftUI

/// A text field to receive keyboard commands sent to this device.
struct KeyboardTestSection: View {
    @State
    private var text: String = ""

    @FocusState
    private var isFocused: Bool

    var body: some View {
        Section {
            TextField("Typed text appears here", text: $text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($isFocused)
            HStack {
                Button(isFocused ? "Resign Focus" : "Focus") {
                    isFocused.toggle()
                }
                Spacer()
                Button("Clear", role: .destructive) {
                    text = ""
                }
                .disabled(text.isEmpty)
            }
            // Without an explicit style, a tap on the row triggers every button.
            .buttonStyle(.bordered)
        } header: {
            Text("Keyboard Test")
        } footer: {
            Text("Focus the text field, then run a script to see how it affects the keyboard.")
        }
    }
}

#Preview {
    List {
        KeyboardTestSection()
    }
}
