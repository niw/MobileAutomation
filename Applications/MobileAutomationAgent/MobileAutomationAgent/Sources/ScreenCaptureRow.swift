//
//  ScreenCaptureRow.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

struct ScreenCaptureRow: View {
    @Environment(AnyScreenCaptureService.self)
    private var screenCapture

    var body: some View {
        SetupRow(
            title: "Screen Capture",
            systemImage: "rectangle.inset.filled.badge.record",
            status: status,
            message: message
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

    private var status: SetupRowStatus {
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

    private var message: Text {
        switch screenCapture.state {
        case .idle, .capturing:
            Text("The agent sees everything on the screen, including notifications")
        case .picking, .starting:
            Text("Starting…")
        case .failed(let message):
            Text(message)
        }
    }
}

#Preview {
    VStack {
        ForEach(
            Array([ScreenCaptureState.idle, .starting, .capturing, .failed(message: "Not available")].enumerated()),
            id: \.offset
        ) { _, state in
            ScreenCaptureRow()
                .environment(PreviewScreenCaptureService(state: state).eraseToAnyScreenCaptureService())
        }
    }
    .padding()
}
