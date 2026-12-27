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
    /// Goes on without waiting for a test of the pointer, which may fail while
    /// the agent still works.
    var onContinue: (() -> Void)?
    var onClose: () -> Void

    @Environment(SetupService.self)
    private var setup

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
            if let onContinue {
                Button(action: onContinue) {
                    Text("Continue")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!canContinue)
            }
        }
    }

    private var canContinue: Bool {
        items.allSatisfy { $0 == .assistiveTouch || setup.isReady($0) }
    }
}

#Preview {
    ScrollView {
        VStack {
            SetupCard(items: SetupItem.allCases, onClose: {
            })
            SetupCard(
                title: "Connect the controller, so that I can go on.",
                items: [.controller],
                onContinue: {
                },
                onClose: {
                }
            )
        }
        .padding()
    }
    .previewEnvironment()
}
