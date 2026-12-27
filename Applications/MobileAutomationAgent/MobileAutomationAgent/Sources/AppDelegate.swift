//
//  AppDelegate.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/18/26.
//

import AppIntents
import Foundation
import UIKit
import UserNotifications

final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Downscale factor applied to every screenshot the agent sees.
    private static let captureScale: CGFloat = 0.5

    let screenCaptureService: ScreenCaptureService
    let userRequestCenter: UserRequestCenter
    let agentService: AgentService
    let voiceCallService: VoiceCallService

    private let backgroundAudioManager: BackgroundAudioManager

    override init() {
        let screenCaptureService = ScreenCaptureService()
        self.screenCaptureService = screenCaptureService
        let captureScale = Self.captureScale
        let liveActivity = LiveActivityManager()
        let userRequestCenter = UserRequestCenter()
        self.userRequestCenter = userRequestCenter
        let agentService = AgentService(
            captureScreen: {
                await screenCaptureService.capture(scale: captureScale)
            },
            settleScreen: { start in
                await screenCaptureService.settle(since: start)
            },
            requests: userRequestCenter,
            liveActivity: liveActivity
        )
        self.agentService = agentService
        let backgroundAudioManager = BackgroundAudioManager()
        self.backgroundAudioManager = backgroundAudioManager
        voiceCallService = VoiceCallService(
            agentService: agentService,
            liveActivity: liveActivity
        ) { isInCall in
            backgroundAudioManager.isInCall = isInCall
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
            await NotificationManager.removeAllRequests()
        }
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        backgroundAudioManager.isInBackground = true
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        backgroundAudioManager.isInBackground = false
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // The main screen shows the question itself.
        if NotificationManager.isRequest(notification) {
            return [.sound, .list]
        }
        return [.banner, .sound, .list]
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
