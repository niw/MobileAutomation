//
//  AgentLiveActivity.swift
//  MobileAutomationAgentWidget
//
//  Created by Yoshimasa Niwa on 5/19/26.
//

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct AgentLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AgentActivityAttributes.self) { context in
            lockScreen(context: context)
                .activityBackgroundTint(.black.opacity(0.6))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    statusIcon(state: context.state)
                        .font(.title3)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    progress(state: context.state)
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.statusText)
                        .font(.headline)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    details(state: context.state)
                }
            } compactLeading: {
                statusIcon(state: context.state)
            } compactTrailing: {
                progress(state: context.state, isCompact: true)
            } minimal: {
                statusIcon(state: context.state)
            }
            // Keeps the text out of the round corners.
            .contentMargins([.horizontal, .bottom], 24, for: .expanded)
        }
    }

    private func lockScreen(context: ActivityViewContext<AgentActivityAttributes>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                statusIcon(state: context.state)
                    .font(.title3)
                Text(context.state.statusText)
                    .font(.headline)
                Spacer()
                progress(state: context.state)
                    .foregroundStyle(.secondary)
            }
            details(state: context.state)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The duration of the call, or the number of steps without a call.
    @ViewBuilder
    private func progress(state: AgentActivityAttributes.ContentState, isCompact: Bool = false) -> some View {
        if let callStartDate = state.callStartDate {
            Text(callStartDate, style: .timer)
                .font(.caption.monospacedDigit())
                .multilineTextAlignment(.trailing)
                // The text would take all the space otherwise.
                .frame(maxWidth: isCompact ? 44 : 64, alignment: .trailing)
        } else if state.phase != .waiting {
            Text(isCompact ? "\(state.step)" : "step \(state.step)")
                .font(.caption.monospacedDigit())
        }
    }

    private func details(state: AgentActivityAttributes.ContentState) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(state.goal ?? "Say what you want the agent to do.")
                    .font(.subheadline)
                    .lineLimit(2)
                if let last = state.lastUpdate, !last.isEmpty {
                    Text(last)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if state.isInCall {
                Button(intent: HangUpIntent()) {
                    Label("Hang Up", systemImage: "phone.down.fill")
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .background(.red, in: .circle)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func statusIcon(state: AgentActivityAttributes.ContentState) -> some View {
        switch state.phase {
        case .waiting:
            Image(systemName: "phone.circle.fill")
                .foregroundStyle(.green)
        case .running:
            Image(systemName: "play.circle.fill")
                .foregroundStyle(.blue)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed:
            Image(systemName: "xmark.octagon.fill")
                .foregroundStyle(.red)
        case .stopped:
            Image(systemName: "stop.circle.fill")
                .foregroundStyle(.orange)
        }
    }
}
