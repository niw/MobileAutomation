//
//  AppDelegate.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/18/26.
//

import Foundation
import UIKit
import UserNotifications

final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Downscale factor applied to every screenshot the agent sees.
    private static let captureScale: CGFloat = 0.5

    let screenCaptureService: ScreenCaptureService
    let agentService: AgentService

    private let backgroundAudioManager = BackgroundAudioManager()

    override init() {
        let screenCaptureService = ScreenCaptureService()
        self.screenCaptureService = screenCaptureService
        let captureScale = Self.captureScale
        agentService = AgentService(
            screenCapture: { settle in
                await screenCaptureService.capture(settle: settle, scale: captureScale)
            },
            imageSize: {
                await screenCaptureService.imageSize
            }
        )

        super.init()
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        backgroundAudioManager.start()
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        backgroundAudioManager.stop()
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
