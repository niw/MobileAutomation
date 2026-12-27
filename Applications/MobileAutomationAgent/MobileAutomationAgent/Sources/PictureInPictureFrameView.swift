//
//  PictureInPictureFrameView.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation
import SwiftUI

/// The picture in the floating window.
///
/// NOTE: This is rendered as an image, so nothing in it can use an animation, or
/// anything that needs UIKit, such as `ProgressView`.
struct PictureInPictureFrameView: View {
    static let size = CGSize(width: 480, height: 320)
    /// Keeps the content out of the round corners, which iOS cuts off. Their
    /// radius is about 80 in the smallest window.
    private static let inset: CGFloat = 34

    var frame: PictureInPictureFrame

    var body: some View {
        content
            .padding(Self.inset)
            .frame(width: Self.size.width, height: Self.size.height)
            .background(.black)
            .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var content: some View {
        switch frame.style {
        case .currentStep:
            PictureInPictureCurrentStepView(content: frame.content)
        case .lastSteps:
            PictureInPictureTranscriptView(content: frame.content)
        }
    }
}
