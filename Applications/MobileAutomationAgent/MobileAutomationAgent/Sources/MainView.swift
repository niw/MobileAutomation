//
//  MainView.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/18/26.
//

import Foundation
import SwiftUI

enum Route: Hashable {
    case transcript
}

struct MainView: View {
    @Environment(AnyAgentService.self)
    private var service

    @Environment(AnyScreenCaptureService.self)
    private var screenCapture

    @Environment(AnyVoiceCallService.self)
    private var voiceCall

    @Environment(\.scenePhase)
    private var scenePhase

    @State
    private var path = NavigationPath()

    @State
    private var isSettingsPresented: Bool = false

    @State
    private var assistiveTouchStatus: AssistiveTouchRow.Status = .untested

    var body: some View {
        @Bindable
        var service = service

        NavigationStack(path: $path) {
            List {
                goalSection
                setupSection
            }
            .onChange(of: isReadyToRun, initial: true) {
                if isReadyToRun {
                    service.prepareRun()
                }
            }
            .onChange(of: service.goal) {
                if isReadyToRun {
                    service.prepareRun()
                }
            }
            .navigationTitle("Mobile Automation Agent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isSettingsPresented = true
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
                if voiceCall.isAvailable || voiceCall.state != .idle {
                    ToolbarItem(placement: .topBarTrailing) {
                        VoiceCallButton(
                            canStart: isSetUp
                        )
                    }
                }
                // A stop button next to the hang-up button would be confusing.
                // During a call, the row of the run has it instead.
                if !isInCall {
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                    ToolbarItem(placement: .topBarTrailing) {
                        runButton
                    }
                }
            }
            .navigationDestination(for: Route.self) { route in
                destination(for: route)
            }
            .sheet(isPresented: $isSettingsPresented, onDismiss: updateAvailability) {
                NavigationStack {
                    SettingsView()
                }
            }
            .alert(
                "Error",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { newValue in
                        if !newValue {
                            clearError()
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {
                    clearError()
                }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    @ViewBuilder
    private var runButton: some View {
        if service.isRunning {
            Button(role: .destructive) {
                service.stopRun()
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
        } else {
            Button {
                service.startRun()
            } label: {
                Label("Run", systemImage: "play.fill")
            }
            .disabled(
                !isSetUp ||
                    service.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
        }
    }

    private var errorMessage: String? {
        service.lastError ?? voiceCall.lastError
    }

    private func clearError() {
        service.lastError = nil
        voiceCall.lastError = nil
    }

    private var isReadyToRun: Bool {
        scenePhase == .active &&
            isSetUp &&
            !service.isRunning
    }

    /// NOTE: AssistiveTouch is not a condition, because its state is unknown
    /// until the user tests it.
    private var isSetUp: Bool {
        service.isConnected &&
            screenCapture.state == .capturing &&
            service.missingKeyProvider == nil
    }

    private func updateAvailability() {
        service.updateAvailability()
        voiceCall.updateAvailability()
    }

    // MARK: - Sections

    @ViewBuilder
    private var goalSection: some View {
        @Bindable
        var service = service

        Section {
            if isInCall {
                VoiceCallRow()
            } else {
                TextField(
                    "e.g. \"Open Settings and toggle Wi-Fi.\"",
                    text: $service.goal,
                    axis: .vertical
                )
                .lineLimit(3 ... 10)
                .autocorrectionDisabled()
            }
            runStateRow
            NavigationLink(value: Route.transcript) {
                LabeledContent("Transcript") {
                    if !service.transcript.isEmpty {
                        Text("\(service.transcript.count)")
                    }
                }
            }
        } header: {
            Text(isInCall ? "Voice Call" : "Goal")
        } footer: {
            if let provider = service.missingKeyProvider {
                warning("Add the \(provider.displayName) API key in Settings to run the agent.")
            } else if !service.isConnected {
                Text("Connect the controller to run the agent.")
            } else if screenCapture.state != .capturing {
                Text("Start screen capture to run the agent.")
            } else if assistiveTouchStatus == .notWorking {
                warning("The pointer test failed. The agent may not be able to click.")
            }
        }
    }

    private func warning(_ message: LocalizedStringKey) -> some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
    }

    /// A call takes the requests from speech, and ignores the typed goal.
    private var isInCall: Bool {
        voiceCall.state != .idle
    }

    @ViewBuilder
    private var runStateRow: some View {
        switch service.runState {
        case .idle:
            EmptyView()
        case .running:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Running…")
                    .foregroundStyle(.secondary)
                if isInCall {
                    Spacer()
                    Button("Stop") {
                        service.stopRun()
                    }
                    .buttonStyle(.bordered)
                }
            }
        case .waiting(let question):
            QuestionRow(question: question)
        case .finished(let success, let summary):
            Label {
                Text(summary?.isEmpty == false ? summary! : (success ? "Completed" : "Stopped"))
                    .lineLimit(3)
            } icon: {
                Image(systemName: success ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .foregroundStyle(success ? .green : .orange)
            }
        case .failed(let message):
            Label {
                Text(message)
                    .lineLimit(3)
            } icon: {
                Image(systemName: "xmark.octagon.fill")
                    .foregroundStyle(.red)
            }
        }
    }

    private var setupSection: some View {
        Section {
            controllerRow
            screenCaptureRow
            AssistiveTouchRow(status: $assistiveTouchStatus)
        } header: {
            Text("Setup")
        } footer: {
            Text("In the AssistiveTouch settings, turn on AssistiveTouch and Show Onscreen Keyboard. The agent needs them for the pointer and the onscreen keyboard.")
        }
    }

    private var controllerRow: some View {
        SetupRow(
            title: "Controller",
            systemImage: "antenna.radiowaves.left.and.right",
            status: controllerStatus,
            message: controllerMessage
        ) {
            switch service.connectionState {
            case .disconnected:
                Button("Connect") {
                    service.connect()
                }
                .buttonStyle(.borderedProminent)
            case .connecting:
                EmptyView()
            case .connected:
                Button("Disconnect") {
                    service.disconnect()
                }
                .buttonStyle(.bordered)
            case .failed:
                Button("Retry") {
                    service.connect()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var controllerStatus: SetupRowStatus {
        switch service.connectionState {
        case .disconnected:
            .inactive
        case .connecting:
            .busy
        case .connected:
            .ready
        case .failed:
            .problem
        }
    }

    private var controllerMessage: Text {
        switch service.connectionState {
        case .disconnected:
            Text("Not connected")
        case .connecting:
            Text("Connecting…")
        case .connected(let name):
            Text(name)
        case .failed(let message):
            Text(message)
        }
    }

    private var screenCaptureRow: some View {
        SetupRow(
            title: "Screen Capture",
            systemImage: "rectangle.inset.filled.badge.record",
            status: screenCaptureStatus,
            message: screenCaptureMessage
        ) {
            switch screenCapture.state {
            case .idle:
                Button("Start") {
                    screenCapture.start()
                }
                .buttonStyle(.borderedProminent)
            case .picking, .starting:
                EmptyView()
            case .capturing:
                Button("Stop") {
                    screenCapture.stop()
                }
                .buttonStyle(.bordered)
            case .failed:
                Button("Retry") {
                    screenCapture.start()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var screenCaptureStatus: SetupRowStatus {
        switch screenCapture.state {
        case .idle:
            .inactive
        case .picking, .starting:
            .busy
        case .capturing:
            .ready
        case .failed:
            .problem
        }
    }

    private var screenCaptureMessage: Text {
        switch screenCapture.state {
        case .idle:
            Text("The agent sees everything on the screen, including notifications")
        case .picking, .starting:
            Text("Starting…")
        case .capturing:
            Text("The agent sees everything on the screen, including notifications")
        case .failed(let message):
            Text(message)
        }
    }

    // MARK: - Routing

    @ViewBuilder
    private func destination(for route: Route) -> some View {
        switch route {
        case .transcript:
            TranscriptView()
        }
    }
}

#Preview("Idle") {
    MainView()
        .previewEnvironment()
}

#Preview("Connected") {
    MainView()
        .environment(
            PreviewAgentService(
                connectionState: .connected(deviceName: "Pico Controller")
            )
            .eraseToAnyAgentService()
        )
        .previewEnvironment()
}

#Preview("In Call") {
    MainView()
        .environment(
            PreviewAgentService(
                connectionState: .connected(deviceName: "Pico Controller"),
                goal: "Open Settings and toggle Wi-Fi."
            )
            .eraseToAnyAgentService()
        )
        .environment(PreviewScreenCaptureService(state: .capturing).eraseToAnyScreenCaptureService())
        .environment(PreviewVoiceCallService(state: .active, isAvailable: true, startDate: .now).eraseToAnyVoiceCallService())
        .previewEnvironment()
}

#Preview("Running") {
    MainView()
        .environment(
            PreviewAgentService(
                connectionState: .connected(deviceName: "Pico Controller"),
                transcript: PreviewAgentService.sampleTranscript,
                runState: .running,
                goal: "Open Settings and toggle Wi-Fi."
            )
            .eraseToAnyAgentService()
        )
        .previewEnvironment()
}
