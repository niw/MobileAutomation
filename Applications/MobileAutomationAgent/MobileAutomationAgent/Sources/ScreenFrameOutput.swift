//
//  ScreenFrameOutput.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/25/26.
//

#if !targetEnvironment(simulator)
import CoreImage
import CoreMedia
import Foundation
@preconcurrency import ScreenCaptureKit
import Synchronization

/// Holds the most recent frame of a screen stream and renders it on demand.
final class ScreenFrameOutput: NSObject, SCStreamOutput, Sendable {
    // The pixel buffer is only read after the stream delivers it.
    private struct Frame: @unchecked Sendable {
        var pixelBuffer: CVPixelBuffer
        var orientation: CGImagePropertyOrientation
    }

    private let latestFrame = Mutex<Frame?>(nil)

    // NOTE: The agent captures while the app is in the background, where iOS
    // rejects GPU work. Rendering has to stay on the CPU.
    private let context = CIContext(options: [.useSoftwareRenderer: true])

    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen,
              sampleBuffer.isValid,
              let pixelBuffer = sampleBuffer.imageBuffer,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(
                  sampleBuffer,
                  createIfNecessary: false
              ) as? [[SCStreamFrameInfo: Any]],
              let info = attachments.first,
              let rawStatus = info[.status] as? Int,
              let status = SCFrameStatus(rawValue: rawStatus),
              status == .complete || status == .started
        else {
            return
        }
        let orientation = (info[.videoOrientation] as? NSNumber)
            .flatMap { CGImagePropertyOrientation(rawValue: $0.uint32Value) }
        let frame = Frame(pixelBuffer: pixelBuffer, orientation: orientation ?? .up)
        latestFrame.withLock { latestFrame in
            latestFrame = frame
        }
    }

    /// Renders the most recent frame upright as PNG, or returns `nil` when no
    /// frame has arrived yet.
    func render(scale: CGFloat) -> CapturedScreen? {
        guard let frame = latestFrame.withLock({ $0 }) else {
            return nil
        }
        let image = CIImage(cvPixelBuffer: frame.pixelBuffer)
            .oriented(frame.orientation)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let bounds = CGRect(
            x: 0,
            y: 0,
            width: max(1, image.extent.width.rounded(.down)),
            height: max(1, image.extent.height.rounded(.down))
        )
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let pngData = context.pngRepresentation(
                  of: image.cropped(to: bounds),
                  format: .RGBA8,
                  colorSpace: colorSpace
              )
        else {
            return nil
        }
        return CapturedScreen(pngData: pngData, imageSize: bounds.size)
    }
}
#endif
