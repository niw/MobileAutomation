//
//  ControllerRow.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

struct ControllerRow: View {
    @Environment(AnyAgentService.self)
    private var service

    var body: some View {
        SetupRow(
            title: "Controller",
            systemImage: "antenna.radiowaves.left.and.right",
            status: status,
            message: message
        ) {
            switch service.connectionState {
            case .disconnected:
                Button("Connect") {
                    service.connect()
                }
                .buttonStyle(.borderedProminent)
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

    private var status: SetupRowStatus {
        switch service.connectionState {
        case .disconnected:
            .inactive
        case .connected:
            .ready
        case .failed:
            .problem
        }
    }

    private var message: Text {
        switch service.connectionState {
        case .disconnected:
            Text("Not connected")
        case .connected(let name):
            Text(name)
        case .failed(let message):
            Text(message)
        }
    }
}

#Preview {
    VStack {
        ForEach(
            Array([ConnectionState.disconnected, .connected(deviceName: "Pico Controller"), .failed(message: "Not found")].enumerated()),
            id: \.offset
        ) { _, state in
            ControllerRow()
                .environment(PreviewAgentService(connectionState: state).eraseToAnyAgentService())
        }
    }
    .padding()
}
