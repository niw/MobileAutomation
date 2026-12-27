//
//  AppDelegate.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/18/26.
//

import AppIntents
import Foundation
import SwiftUI
import UIKit
import UserNotifications

final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    let screenCaptureService: ScreenCaptureService
    let userRequestCenter: UserRequestCenter
    let agentService: AgentService
    let chat: Chat
    let setupService: SetupService
    let voiceCallService: VoiceCallService
    let transcriptPictureInPicture: TranscriptPictureInPicture

    private let backgroundAudioManager: BackgroundAudioManager

    override init() {
        let screenCaptureService = ScreenCaptureService()
        self.screenCaptureService = screenCaptureService
        let liveActivity = LiveActivityManager()
        let userRequestCenter = UserRequestCenter()
        self.userRequestCenter = userRequestCenter
        let chat = Chat(store: ChatStore())
        self.chat = chat
        let agentService = AgentService(
            chat: chat,
            screenCapture: screenCaptureService,
            requests: userRequestCenter,
            liveActivity: liveActivity
        )
        self.agentService = agentService
        setupService = SetupService(
            agentService: agentService.eraseToAnyAgentService(),
            screenCapture: screenCaptureService.eraseToAnyScreenCaptureService(),
            requests: userRequestCenter
        )
        userRequestCenter.add(setupService)
        let backgroundAudioManager = BackgroundAudioManager()
        self.backgroundAudioManager = backgroundAudioManager
        let voiceCallService = VoiceCallService(
            agentService: agentService,
            chat: chat,
            liveActivity: liveActivity
        ) { isInCall in
            backgroundAudioManager.isInCall = isInCall
        }
        self.voiceCallService = voiceCallService
        transcriptPictureInPicture = TranscriptPictureInPicture(chat: chat) {
            TranscriptPictureInPicture.Activity(
                isRunning: agentService.isRunning,
                isInCall: voiceCallService.state != .idle,
                callStartDate: voiceCallService.startDate,
                isRequestPending: userRequestCenter.pending != nil
            )
        } onAudioSessionUseChange: { isUsed in
            backgroundAudioManager.isFloatingWindowReady = isUsed
        }

        super.init()

        // An intent can launch this app, so this has to be ready early.
        let voiceCallControl = VoiceCallControl { [voiceCallService] in
            voiceCallService.hangUp()
        }
        AppDependencyManager.shared.add(dependency: voiceCallControl)
        let questionControl = QuestionControl { [userRequestCenter] id, choice in
            userRequestCenter.respond(.choice(choice), to: id)
        }
        AppDependencyManager.shared.add(dependency: questionControl)
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Task {
            await chat.load()
        }
        agentService.startConnectingAutomatically()
        setupService.start()
        transcriptPictureInPicture.updateAvailability()
        Task {
            await NotificationManager.removeAllRequests()
        }
        return true
    }

    // NOTE: UIKit does not call `applicationDidEnterBackground` and
    // `applicationWillEnterForeground`, because this app uses scenes.
    func scenePhaseDidChange(to scenePhase: ScenePhase) {
        let isInBackground = scenePhase == .background
        backgroundAudioManager.isInBackground = isInBackground
        if isInBackground {
            saveChat()
        }
    }

    private func saveChat() {
        let application = UIApplication.shared
        let identifier = application.beginBackgroundTask()
        Task {
            await chat.flush()
            application.endBackgroundTask(identifier)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // The chat shows the same.
        [.sound, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let userResponse = NotificationManager.userResponse(of: response)
        // NOTE: The `async` variant of this method calls the completion handler
        // on another thread, which UIKit does not allow.
        Task { @MainActor in
            if let userResponse, !userRequestCenter.respond(userResponse.response, to: userResponse.id) {
                await NotificationManager.notifyRequestExpired()
            }
            completionHandler()
        }
    }
}
