//
//  OpenAgentSettingsAction.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

/// Opens the settings of this app from anywhere in the main screen.
struct OpenAgentSettingsAction {
    /// The view that presents the settings. An equal action causes no updates.
    var isPresented: Binding<Bool>?

    @MainActor
    func callAsFunction() {
        isPresented?.wrappedValue = true
    }
}

extension EnvironmentValues {
    @Entry
    var openAgentSettings = OpenAgentSettingsAction()
}
