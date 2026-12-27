//
//  MainApp.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 5/18/26.
//

import Foundation
import SwiftUI

@main
struct MainApp: App {
    @UIApplicationDelegateAdaptor
    private var appDelegate: AppDelegate

    @Environment(\.scenePhase)
    private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainView()
                .appDelegateEnvironment(appDelegate: appDelegate)
        }
        .onChange(of: scenePhase) {
            appDelegate.scenePhaseDidChange(to: scenePhase)
        }
    }
}
