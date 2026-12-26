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
    enum Status {
        case untested
        case testing
        case working
        case notWorking
    }

    @Binding
    var status: Status

    @Environment(AnyAgentService.self)
    private var service

    @Environment(\.scenePhase)
    private var scenePhase

    @State
    private var target = PointerTarget()

    @State
    private var testTask: Task<Void, Never>?

    var body: some View {
        SetupRow(
            title: "AssistiveTouch",
            systemImage: "cursorarrow.rays",
            status: rowStatus,
            message: Text(message),
            link: SetupRowLink(title: "Open Settings", action: openSettings)
        ) {
            Button("Test") {
                test()
            }
            .buttonStyle(.bordered)
            .disabled(!service.isConnected || service.isRunning || status == .testing)
            .overlay {
                if status == .testing {
                    PointerTargetView(target: target)
                }
            }
        }
        .onChange(of: scenePhase) {
            // The user may change the setting while this app is not visible.
            if scenePhase == .background {
                reset()
            }
        }
        .onChange(of: service.isConnected) {
            reset()
        }
    }

    private var message: LocalizedStringKey {
        switch status {
        case .untested:
            "Not tested"
        case .testing:
            "Testing…"
        case .working:
            "The pointer works"
        case .notWorking:
            "The test click did not arrive"
        }
    }

    private var rowStatus: SetupRowStatus {
        switch status {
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

    private func test() {
        status = .testing
        testTask = Task {
            do {
                let isWorking = try await target.receivesClick(service.click(at:))
                try Task.checkCancellation()
                status = isWorking ? .working : .notWorking
            } catch {
                guard !Task.isCancelled else {
                    return
                }
                status = .untested
                service.lastError = error.localizedDescription
            }
        }
    }

    private func reset() {
        testTask?.cancel()
        testTask = nil
        status = .untested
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
    List {
        AssistiveTouchRow(status: .constant(.untested))
        AssistiveTouchRow(status: .constant(.testing))
        AssistiveTouchRow(status: .constant(.working))
        AssistiveTouchRow(status: .constant(.notWorking))
    }
    .environment(
        PreviewAgentService(connectionState: .connected(deviceName: "Pico Controller"))
            .eraseToAnyAgentService()
    )
}
