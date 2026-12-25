//
//  ToggleSoftwareKeyboardEditorView.swift
//  MobileAutomationClient
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import Foundation
import SwiftUI

struct ToggleSoftwareKeyboardEditorView: View {
    var initial: Command?
    var onCommit: (Command) -> Void

    @Environment(\.dismiss)
    private var dismiss

    var body: some View {
        Form {
            Section {
                Label("Eject Key", systemImage: "eject")
            } footer: {
                Text("Shows or hides the software keyboard while a text field is focused.")
            }
        }
        .navigationTitle("Toggle Software Keyboard")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    onCommit(initial ?? Command(kind: .toggleSoftwareKeyboard))
                    dismiss()
                } label: {
                    Label(initial == nil ? "Add" : "Save", systemImage: "checkmark")
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        ToggleSoftwareKeyboardEditorView(initial: nil) { _ in }
    }
}
