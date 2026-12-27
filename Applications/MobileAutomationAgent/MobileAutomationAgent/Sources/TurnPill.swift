//
//  TurnPill.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

/// The state of a turn. Tapping it shows the transcript.
struct TurnPill: View {
    var turn: ChatTurn

    var body: some View {
        NavigationLink(value: Route.transcript(turn.id)) {
            HStack(spacing: 8) {
                icon
                title
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.fill.tertiary, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    private var title: Text {
        if turn.state == .running {
            return Text(turn.activity ?? "Thinking…")
        }
        // The app may have ended before the turn.
        guard let endDate = turn.endDate else {
            return Text("^[\(turn.actionCount) action](inflect: true)")
        }
        let duration = Duration.seconds(max(0, endDate.timeIntervalSince(turn.startDate)))
        return Text("^[\(turn.actionCount) action](inflect: true) · \(duration.formatted(.time(pattern: .minuteSecond)))")
    }

    @ViewBuilder
    private var icon: some View {
        switch turn.state {
        case .running:
            ProgressView()
                .controlSize(.small)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .accessibilityLabel("Done")
        case .unsuccessful:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
                .accessibilityLabel("Not done")
        case .waiting:
            Image(systemName: "questionmark.circle.fill")
                .foregroundStyle(.orange)
                .accessibilityLabel("Needed you")
        case .failed:
            Image(systemName: "xmark.octagon.fill")
                .foregroundStyle(.red)
                .accessibilityLabel("Failed")
        case .stopped:
            Image(systemName: "stop.circle.fill")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Stopped")
        }
    }
}

#Preview {
    NavigationStack {
        VStack(alignment: .leading) {
            TurnPill(turn: ChatTurn(request: "Turn off Wi-Fi"))
            ForEach([ChatTurn.State.succeeded, .unsuccessful, .waiting, .failed, .stopped], id: \.self) { state in
                TurnPill(turn: ChatTurn(request: "", endDate: .now + 21, state: state))
            }
        }
    }
}
