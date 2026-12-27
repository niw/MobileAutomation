//
//  LiveActivityManager.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/19/26.
//

@preconcurrency import ActivityKit
import Foundation

/// Shows a run or a voice call in a Live Activity.
///
/// NOTE: iOS starts an activity only while this app is in the foreground. A
/// call starts there, but its runs mostly start while the user is in another
/// app. The activity of a call therefore stays until the call ends, and its
/// runs only update it.
@MainActor
final class LiveActivityManager: UserRequestPresenter {
    private typealias ContentState = AgentActivityAttributes.ContentState

    private var activity: Activity<AgentActivityAttributes>?
    private var state = ContentState(phase: .stopped, statusText: "")

    /// Keeps the updates in order.
    private var updateTask: Task<Void, Never>?

    init() {
        // These are left from a process that did not end them.
        for activity in Activity<AgentActivityAttributes>.activities {
            enqueue {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    // MARK: - Call

    func startCall() {
        guard !state.isInCall else {
            return
        }
        // A run that is already in progress keeps its state.
        if !isWorking {
            state = ContentState(phase: .waiting, statusText: "Connecting…")
        }
        state.isInCall = true
        show()
    }

    func callDidConnect(at date: Date) {
        guard state.isInCall else {
            return
        }
        state.callStartDate = date
        if state.phase == .waiting {
            state.statusText = "In Call"
        }
        show()
    }

    /// A run or request that is still open keeps the activity.
    func endCall() {
        guard state.isInCall else {
            return
        }
        state.isInCall = false
        state.callStartDate = nil
        if isWorking {
            show()
        } else {
            end(dismissalPolicy: .immediate)
        }
    }

    // MARK: - Run

    private var isWorking: Bool {
        state.phase == .running || state.phase == .asking
    }

    func start(goal: String) {
        state = ContentState(
            phase: .running,
            statusText: "Running…",
            goal: goal,
            isInCall: state.isInCall,
            callStartDate: state.callStartDate
        )
        show()
    }

    func update(statusText: String, lastUpdate: String?) {
        guard state.phase == .running else {
            return
        }
        state.statusText = statusText
        state.lastUpdate = lastUpdate
        state.step &+= 1
        show()
    }

    func finish(success: Bool, summary: String?) {
        guard state.phase == .running else {
            return
        }
        state.phase = success ? .succeeded : .failed
        state.statusText = success ? "Done" : "Failed"
        state.lastUpdate = summary
        finishRun(dismissalPolicy: .after(.now + 30))
    }

    /// The response starts another run, or stops this.
    ///
    /// NOTE: This has no alert, because there is a notification as well.
    func present(_ request: UserRequest) {
        guard state.phase == .running else {
            return
        }
        state.phase = .asking
        state.statusText = request.setupItems == nil ? "Question" : "Setup Needed"
        state.lastUpdate = nil
        state.question = AgentActivityAttributes.Question(
            id: request.id,
            text: request.text,
            choices: request.choices
        )
        show()
    }

    /// NOTE: A run that continues after the response has already replaced the
    /// request. iOS would not start another activity for it in the background.
    func withdraw(_ request: UserRequest) {
        guard state.question?.id == request.id else {
            return
        }
        stop()
    }

    func stop() {
        guard isWorking else {
            return
        }
        state.question = nil
        state.phase = .stopped
        state.statusText = "Stopped"
        state.lastUpdate = nil
        finishRun(dismissalPolicy: .immediate)
    }

    private func finishRun(dismissalPolicy: ActivityUIDismissalPolicy) {
        if state.isInCall {
            show()
        } else {
            end(dismissalPolicy: dismissalPolicy)
        }
    }

    // MARK: - Activity

    private func show() {
        let content = ActivityContent(state: state, staleDate: nil)
        guard let activity else {
            // The updates of a run without an activity do not start one.
            guard state.step == 0, ActivityAuthorizationInfo().areActivitiesEnabled else {
                return
            }
            activity = try? Activity.request(
                attributes: AgentActivityAttributes(),
                content: content,
                pushType: nil
            )
            return
        }
        enqueue {
            await activity.update(content)
        }
    }

    private func end(dismissalPolicy: ActivityUIDismissalPolicy) {
        guard let activity else {
            return
        }
        self.activity = nil
        let content = ActivityContent(state: state, staleDate: nil)
        enqueue {
            await activity.end(content, dismissalPolicy: dismissalPolicy)
        }
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previousTask = updateTask
        updateTask = Task {
            await previousTask?.value
            await operation()
        }
    }
}
