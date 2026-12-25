//
//  ModelSpeedSection.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Foundation
import SwiftUI

struct ModelSpeedSection: View {
    var supportsFastMode: Bool

    @AppStorage(Configuration.UserDefaultsKey.effort)
    private var effort: EffortSetting = Configuration.Defaults.effort

    @AppStorage(Configuration.UserDefaultsKey.isFastModeEnabled)
    private var isFastModeEnabled: Bool = Configuration.Defaults.isFastModeEnabled

    var body: some View {
        Section {
            Picker("Reasoning Effort", selection: $effort) {
                ForEach(EffortSetting.allCases) { value in
                    Text(value.displayName).tag(value)
                }
            }
            if supportsFastMode {
                Toggle("Fast Mode", isOn: $isFastModeEnabled)
            }
        } header: {
            Text("Speed")
        } footer: {
            if supportsFastMode {
                Text("Low effort is the fastest. Choose Model Default for a model without this setting. Fast Mode costs more for each request.")
            } else {
                Text("Low effort is the fastest. Choose Model Default for a model without this setting.")
            }
        }
    }
}

#Preview {
    Form {
        ModelSpeedSection(supportsFastMode: true)
    }
}
