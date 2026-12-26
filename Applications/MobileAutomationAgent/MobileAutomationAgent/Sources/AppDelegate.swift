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
    let agentService: AgentService
    let voiceCallService: VoiceCallService

    private let backgroundAudioManager: BackgroundAudioManager

    override init() {
        let screenCaptureService = ScreenCaptureService()
        self.screenCaptureService = screenCaptureService
        let captureScale = Self.captureScale
        let liveActivity = LiveActivityManager()
        let agentService = AgentService(
            captureScreen: {
                await screenCaptureService.capture(scale: captureScale)
            },
            settleScreen: { start in
                await screenCaptureService.settle(since: start)
            },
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
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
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
        [.banner, .sound, .list]
    }
}
