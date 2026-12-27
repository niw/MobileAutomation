//
//  FloatingTranscriptSettingsSection.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

struct FloatingTranscriptSettingsSection: View {
    @AppStorage(Configuration.UserDefaultsKey.isFloatingTranscriptEnabled)
    private var isEnabled: Bool = Configuration.Defaults.isFloatingTranscriptEnabled

    var body: some View {
        Section {
            Toggle("Floating Transcript", isOn: $isEnabled)
        } footer: {
            Text("Shows the last steps of the agent in a floating window when you leave the app during its work or a voice call. The window can cover what the agent needs to see. Move it, or swipe it to the edge of the screen to hide it.")
        }
    }
}

#Preview {
    Form {
        FloatingTranscriptSettingsSection()
    }
}
