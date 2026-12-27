//
//  MainView.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/18/26.
//

import Foundation
import SwiftUI

enum Route: Hashable {
    case transcript(ChatTurn.ID)
}

struct MainView: View {
    @Environment(AnyAgentService.self)
    private var service

    @Environment(AnyVoiceCallService.self)
    private var voiceCall

    @Environment(SetupService.self)
    private var setup

    /// `nil` in previews.
    @Environment(TranscriptPictureInPicture.self)
    private var pictureInPicture: TranscriptPictureInPicture?

    @Environment(\.scenePhase)
    private var scenePhase

    @State
    private var path = NavigationPath()

    @State
    private var isSettingsPresented: Bool = false

    @FocusState
    private var isComposerFocused: Bool

    var body: some View {
        NavigationStack(path: $path) {
            ChatView(isComposerFocused: $isComposerFocused)
                .environment(\.openAgentSettings, OpenAgentSettingsAction(isPresented: $isSettingsPresented))
                .navigationTitle("Agent")
                .navigationSubtitle(callStatus ?? Text(verbatim: ""))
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
                            VoiceCallButton(canStart: service.missingKeyProvider == nil)
                        }
                    }
                }
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .transcript(let turnID):
                        TranscriptView(turnID: turnID)
                    }
                }
        }
        .background {
            if let window = pictureInPicture?.window {
                PictureInPictureSourceView(view: window.sourceView)
                    .id(ObjectIdentifier(window))
                    .frame(width: 240, height: 160)
            }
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
        // The keyboard would return together with the chat, and cover the composer.
        .onChange(of: path) {
            isComposerFocused = false
        }
        .onChange(of: isSettingsPresented) {
            isComposerFocused = false
        }
        .onChange(of: scenePhase) {
            // The user may change AssistiveTouch while this app is not visible.
            if scenePhase == .background {
                setup.resetPointerTest()
            }
            if scenePhase == .active {
                pictureInPicture?.appDidBecomeActive()
            }
        }
    }

    private var callStatus: Text? {
        switch voiceCall.state {
        case .idle:
            nil
        case .connecting:
            Text("Connecting…")
        case .active:
            if let startDate = voiceCall.startDate {
                Text("In Call \(Text(startDate, style: .timer))")
            } else {
                Text("In Call")
            }
        case .ending:
            Text("Hanging Up…")
        }
    }

    private var errorMessage: String? {
        service.lastError ?? voiceCall.lastError
    }

    private func clearError() {
        service.lastError = nil
        voiceCall.lastError = nil
    }

    private func updateAvailability() {
        service.updateAvailability()
        voiceCall.updateAvailability()
        pictureInPicture?.updateAvailability()
    }
}

#Preview("Empty") {
    MainView()
        .previewEnvironment()
}

#Preview("Setup") {
    let service = PreviewAgentService(missingKeyProvider: .anthropic).eraseToAnyAgentService()
    MainView()
        .environment(service)
        .environment(
            SetupService(
                agentService: service,
                screenCapture: PreviewScreenCaptureService().eraseToAnyScreenCaptureService(),
                card: SetupService.Card(items: SetupItem.allCases, closesAutomatically: true)
            )
        )
        .previewEnvironment()
}

#Preview("In Call") {
    MainView()
        .environment(PreviewAgentService(isRunning: true).eraseToAnyAgentService())
        .environment(Chat.sample)
        .environment(PreviewVoiceCallService(state: .active, isAvailable: true, startDate: .now).eraseToAnyVoiceCallService())
        .previewEnvironment()
}
