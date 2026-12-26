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

    var body: some View {
        @Bindable
        var service = service

        NavigationStack(path: $path) {
            List {
                deviceSection
                screenSection
                goalSection
                transcriptSection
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
                            canStart: service.isConnected && screenCapture.state == .capturing
                        )
                    }
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
                ToolbarItem(placement: .topBarTrailing) {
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
                            !service.isConnected ||
                                screenCapture.state != .capturing ||
                                service.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        )
                    }
                }
            }
            .navigationDestination(for: Route.self) { route in
                destination(for: route)
            }
            .sheet(isPresented: $isSettingsPresented, onDismiss: voiceCall.updateAvailability) {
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

    private var errorMessage: String? {
        service.lastError ?? voiceCall.lastError
    }

    private func clearError() {
        service.lastError = nil
        voiceCall.lastError = nil
    }

    private var isReadyToRun: Bool {
        scenePhase == .active &&
            service.isConnected &&
            !service.isRunning &&
            screenCapture.state == .capturing
    }

    // MARK: - Sections

    private var deviceSection: some View {
        Section {
            switch service.connectionState {
            case .disconnected:
                HStack {
                    Label("Disconnected", systemImage: "circle.dotted")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Connect") {
                        service.connect()
                    }
                    .buttonStyle(.borderedProminent)
                }
            case .connecting:
                HStack {
                    ProgressView()
                    Text("Connecting…")
                    Spacer()
                }
            case .connected(let name):
                HStack {
                    Label {
                        VStack(alignment: .leading) {
                            Text("Connected")
                            Text(name)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } icon: {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    Button("Disconnect") {
                        service.disconnect()
                    }
                    .buttonStyle(.bordered)
                }
            case .failed(let message):
                VStack(alignment: .leading, spacing: 8) {
                    Label("Failed", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Spacer()
                        Button("Retry") {
                            service.connect()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            AssistiveTouchRow()
        } header: {
            Text("Device")
        } footer: {
            Text("Hint: In the AssistiveTouch settings, also turn on Show Onscreen Keyboard. It lets the agent use the onscreen keyboard while the controller is connected as a hardware keyboard.")
        }
    }

    private var screenSection: some View {
        Section {
            switch screenCapture.state {
            case .idle:
                HStack {
                    Label("Not Capturing", systemImage: "rectangle.dashed")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Start") {
                        screenCapture.start()
                    }
                    .buttonStyle(.borderedProminent)
                }
            case .picking, .starting:
                HStack {
                    ProgressView()
                    Text("Starting…")
                    Spacer()
                }
            case .capturing:
                HStack {
                    Label {
                        Text("Capturing")
                    } icon: {
                        Image(systemName: "rectangle.inset.filled.badge.record")
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    Button("Stop") {
                        screenCapture.stop()
                    }
                    .buttonStyle(.bordered)
                }
            case .failed(let message):
                VStack(alignment: .leading, spacing: 8) {
                    Label("Failed", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Spacer()
                        Button("Retry") {
                            screenCapture.start()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
        } header: {
            Text("Screen")
        } footer: {
            Text("The agent sees everything on this screen, including notifications.")
        }
    }

    @ViewBuilder
    private var goalSection: some View {
        @Bindable
        var service = service

        Section {
            TextField(
                "e.g. \"Open Settings and toggle Wi-Fi.\"",
                text: $service.goal,
                axis: .vertical
            )
            .lineLimit(3 ... 10)
            .autocorrectionDisabled()
            runStateRow
        } header: {
            Text("Goal")
        } footer: {
            if !service.isConnected {
                Text("Connect to a device to run the agent.")
            } else if screenCapture.state != .capturing {
                Text("Start screen capture to run the agent.")
            }
        }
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
            }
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

    private var transcriptSection: some View {
        Section("Transcript") {
            NavigationLink(value: Route.transcript) {
                Label {
                    HStack {
                        Text("Agent Transcript")
                        Spacer()
                        if !service.transcript.isEmpty {
                            Text("\(service.transcript.count)")
                                .foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: "text.bubble")
                }
            }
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
        .environment(PreviewVoiceCallService(state: .active, isAvailable: true).eraseToAnyVoiceCallService())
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
