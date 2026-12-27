//
//  PreviewEnvironmentViewModifier.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 6/8/26.
//

import Foundation
import SwiftUI

struct PreviewEnvironmentViewModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .environment(PreviewAgentService().eraseToAnyAgentService())
            .environment(Chat())
            .environment(SetupService(
                agentService: PreviewAgentService().eraseToAnyAgentService(),
                screenCapture: PreviewScreenCaptureService().eraseToAnyScreenCaptureService()
            ))
            .environment(UserRequestCenter())
            .environment(PreviewScreenCaptureService().eraseToAnyScreenCaptureService())
            .environment(PreviewVoiceCallService().eraseToAnyVoiceCallService())
    }
}

extension View {
    func previewEnvironment() -> some View {
        modifier(PreviewEnvironmentViewModifier())
    }
}
