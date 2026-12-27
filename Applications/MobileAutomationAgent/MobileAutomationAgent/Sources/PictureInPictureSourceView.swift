//
//  PictureInPictureSourceView.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import AVFoundation
import Foundation
import SwiftUI
import UIKit

/// Where the floating window comes from when the user leaves the app.
///
/// NOTE: iOS starts the window by itself only if this is in the window of the
/// app. It does not have to be visible, so it can be behind the other views.
struct PictureInPictureSourceView: UIViewRepresentable {
    final class LayerView: UIView {
        override static var layerClass: AnyClass {
            AVSampleBufferDisplayLayer.self
        }

        var displayLayer: AVSampleBufferDisplayLayer {
            layer as! AVSampleBufferDisplayLayer
        }
    }

    var view: LayerView

    func makeUIView(context: Context) -> LayerView {
        view
    }

    func updateUIView(_ view: LayerView, context: Context) {
    }
}
