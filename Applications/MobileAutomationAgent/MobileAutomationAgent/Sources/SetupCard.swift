//
//  SetupCard.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

struct SetupCard: View {
    var title: String = "Set Up"
    var items: [SetupItem]
    var onClose: () -> Void

    var body: some View {
        CardView(title: Text(title), systemImage: "wrench.and.screwdriver.fill", onClose: onClose) {
            ForEach(items) { item in
                switch item {
                case .apiKey:
                    ApiKeyRow()
                case .controller:
                    ControllerRow()
                case .screenCapture:
                    ScreenCaptureRow()
                case .assistiveTouch:
                    AssistiveTouchRow()
                }
            }
        }
    }
}

#Preview {
    ScrollView {
        SetupCard(items: SetupItem.allCases) {
        }
        .padding()
    }
    .previewEnvironment()
}
