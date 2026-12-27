//
//  SetupRow.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

import Foundation
import SwiftUI

enum SetupRowStatus {
    case inactive
    case busy
    case ready
    case problem
}

/// A tappable text below the message of a row.
struct SetupRowLink {
    var title: LocalizedStringKey
    var action: @MainActor () -> Void
}

/// Something that has to be ready before the agent can run.
struct SetupRow<Action: View>: View {
    var title: LocalizedStringKey
    var systemImage: String
    var status: SetupRowStatus
    var message: Text
    var link: SetupRowLink?

    @ViewBuilder
    var action: Action

    @ScaledMetric
    private var iconWidth: CGFloat = 28

    @Environment(\.dynamicTypeSize)
    private var dynamicTypeSize

    var body: some View {
        // Large text needs the whole width.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout())
        layout {
            Label {
                VStack(alignment: .leading) {
                    Text(title)
                    message
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let link {
                        Button(link.title, action: link.action)
                            .buttonStyle(SetupRowLinkButtonStyle())
                    }
                }
            } icon: {
                icon
            }
            .labelReservedIconWidth(iconWidth)
            .frame(maxWidth: .infinity, alignment: .leading)
            action
                .fixedSize()
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch status {
        case .inactive:
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
        case .busy:
            ProgressView()
        case .ready:
            Image(systemName: systemImage)
                .foregroundStyle(.green)
        case .problem:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }
}

private struct SetupRowLinkButtonStyle: ButtonStyle {
    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label
            .font(.caption)
            .foregroundStyle(.tint)
            .opacity(configuration.isPressed ? 0.5 : 1)
            // A larger area to tap, without a higher row.
            .padding(12)
            .contentShape(.rect)
            .padding(-12)
    }
}

#Preview {
    List {
        SetupRow(
            title: "Controller",
            systemImage: "antenna.radiowaves.left.and.right",
            status: .inactive,
            message: Text("Not connected")
        ) {
            Button("Connect") {
            }
            .buttonStyle(.borderedProminent)
        }
        SetupRow(
            title: "Controller",
            systemImage: "antenna.radiowaves.left.and.right",
            status: .ready,
            message: Text("Pico Controller")
        ) {
            Button("Disconnect") {
            }
            .buttonStyle(.bordered)
        }
    }
}
