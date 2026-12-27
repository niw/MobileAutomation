//
//  ChatComposer.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

struct ChatComposer: View {
    var isFocused: FocusState<Bool>.Binding
    var onSend: () -> Void

    @Environment(AnyAgentService.self)
    private var service

    @Environment(UserRequestCenter.self)
    private var requests

    @State
    private var draft: String = ""

    var body: some View {
        GlassEffectContainer {
            HStack(alignment: .bottom, spacing: 8) {
                TextField(requests.pending == nil ? "Message" : "Answer", text: $draft, axis: .vertical)
                    .lineLimit(1 ... 6)
                    .focused(isFocused)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
                button
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .onChange(of: draft) {
            if !isDraftEmpty, service.missingKeyProvider == nil, !service.isRunning {
                service.prepareRun()
            }
        }
    }

    @ViewBuilder
    private var button: some View {
        if service.isRunning, isDraftEmpty {
            Button {
                service.stopRun()
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
        } else {
            Button(action: send) {
                Label("Send", systemImage: "arrow.up")
            }
            .disabled(isDraftEmpty || service.missingKeyProvider != nil)
        }
    }

    private var isDraftEmpty: Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        guard service.send(draft) else {
            return
        }
        draft = ""
        // The agent types into whatever has the focus.
        isFocused.wrappedValue = false
        onSend()
    }
}

#Preview {
    @Previewable
    @FocusState
    var isFocused: Bool

    VStack {
        ChatComposer(isFocused: $isFocused) {
        }
        ChatComposer(isFocused: $isFocused) {
        }
        .environment(PreviewAgentService(isRunning: true).eraseToAnyAgentService())
    }
    .previewEnvironment()
}
