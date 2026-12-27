//
//  AppDelegate.swift
//  MobileAutomationClient
//
//  Created by Yoshimasa Niwa on 5/18/26.
//

import Foundation
import UIKit

final class AppDelegate: UIResponder, UIApplicationDelegate {
    let mainService: MainService

    private let backgroundAudioManager = BackgroundAudioManager()

    override init() {
        mainService = MainService()

        super.init()
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        mainService.startConnectingAutomatically()
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        backgroundAudioManager.start()
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        backgroundAudioManager.stop()
    }
}
