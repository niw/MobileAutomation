//
//  AssistiveTouchRow.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import Accessibility
import Foundation
import SwiftUI

/// NOTE: iOS reports whether AssistiveTouch is on only during Guided Access, so
/// this row can't show the setting. It can only test if a click arrives.
struct AssistiveTouchRow: View {
    @Environment(AnyAgentService.self)
    private var service

    @Environment(SetupService.self)
    private var setup

    var body: some View {
        SetupRow(
            title: "AssistiveTouch",
            systemImage: "cursorarrow.rays",
            status: status,
            message: Text(message),
            link: SetupRowLink(title: "Open Settings", action: openSettings)
        ) {
            Button("Test") {
                setup.testPointer()
            }
            .buttonStyle(.bordered)
            .disabled(!service.isConnected || service.isRunning || setup.pointerStatus == .testing)
            .overlay {
                if setup.pointerStatus == .testing {
                    PointerTargetView(target: setup.pointerTarget)
                }
            }
        }
    }

    private var message: LocalizedStringKey {
        switch setup.pointerStatus {
        case .untested:
            "Turn on AssistiveTouch and Show Onscreen Keyboard, then test the pointer"
        case .testing:
            "Testing…"
        case .working:
            "The pointer works"
        case .notWorking:
            "The test click did not arrive"
        }
    }

    private var status: SetupRowStatus {
        switch setup.pointerStatus {
        case .untested:
            .inactive
        case .testing:
            .busy
        case .working:
            .ready
        case .notWorking:
            .problem
        }
    }

    private func openSettings() {
        Task {
            do {
                try await AccessibilitySettings.openSettings(for: .assistiveTouch)
            } catch {
                service.lastError = "Open Settings → Accessibility → Touch → AssistiveTouch."
            }
        }
    }
}

#Preview {
    let service = PreviewAgentService(connectionState: .connected(deviceName: "Pico Controller"))
        .eraseToAnyAgentService()
    VStack {
        ForEach([SetupService.PointerStatus.untested, .testing, .working, .notWorking], id: \.self) { status in
            AssistiveTouchRow()
                .environment(
                    SetupService(
                        agentService: service,
                        screenCapture: PreviewScreenCaptureService().eraseToAnyScreenCaptureService(),
                        pointerStatus: status
                    )
                )
        }
    }
    .padding()
    .environment(service)
}
