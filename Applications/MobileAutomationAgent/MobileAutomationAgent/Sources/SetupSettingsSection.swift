//
//  SetupSettingsSection.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

struct SetupSettingsSection: View {
    @Environment(SetupService.self)
    private var setup

    @Environment(\.dismiss)
    private var dismiss

    var body: some View {
        Section {
            Button("Show Setup in Chat") {
                setup.showAllItems()
                dismiss()
            }
        } header: {
            Text("Setup")
        } footer: {
            Text("Connect or disconnect the controller, start or stop the screen capture, and test AssistiveTouch.")
        }
    }
}

#Preview {
    Form {
        SetupSettingsSection()
    }
    .previewEnvironment()
}
