//
//  PictureInPictureFrame.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import Foundation

/// One picture of the floating window.
struct PictureInPictureFrame: Equatable {
    var content: PictureInPictureContent
    var style: FloatingTranscriptStyle
}
