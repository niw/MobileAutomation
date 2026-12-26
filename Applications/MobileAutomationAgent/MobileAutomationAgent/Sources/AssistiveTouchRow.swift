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

    @Environment(AnyAgentService.self)
    private var service

    @Environment(\.scenePhase)
    private var scenePhase

    @State
    private var status: Status

    @State
    private var target = PointerTarget()

    @State
    private var testTask: Task<Void, Never>?

    init(status: Status = .untested) {
        _status = State(initialValue: status)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                VStack(alignment: .leading) {
                    Text("AssistiveTouch")
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                icon
            }
            HStack {
                Spacer()
                Button("Test") {
                    test()
                }
                .disabled(!service.isConnected || service.isRunning || status == .testing)
                .overlay {
                    if status == .testing {
                        PointerTargetView(target: target)
                    }
                }
                Button("Settings") {
                    openSettings()
                }
            }
            .buttonStyle(.bordered)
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
            "Turn it on to let the agent use the pointer."
        case .testing:
            "Clicking the Test button with the controller…"
        case .working:
            "The pointer works."
        case .notWorking:
            "The test click did not arrive. Turn on AssistiveTouch and test again."
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch status {
        case .untested, .testing:
            Image(systemName: "cursorarrow.rays")
                .foregroundStyle(.secondary)
        case .working:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .notWorking:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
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
        AssistiveTouchRow()
        AssistiveTouchRow(status: .testing)
        AssistiveTouchRow(status: .working)
        AssistiveTouchRow(status: .notWorking)
    }
    .environment(
        PreviewAgentService(connectionState: .connected(deviceName: "Pico Controller"))
            .eraseToAnyAgentService()
    )
}
