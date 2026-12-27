//
//  PictureInPictureFrameRenderer.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/27/26.
//

import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import SwiftUI

/// Renders the content of the floating window as a video frame.
///
/// NOTE: The app is in the background most of the time, where iOS rejects GPU
/// work. `ImageRenderer` draws into a bitmap context on the CPU.
@MainActor
enum PictureInPictureFrameRenderer {
    private static let scale: CGFloat = 2

    static func render(
        _ content: PictureInPictureContent,
        at time: CMTime
    ) throws -> CMReadySampleBuffer<CMSampleBuffer.DynamicContent> {
        let size = PictureInPictureTranscriptView.size
        var attributes = CVPixelBufferCreationAttributes(
            pixelFormatType: CVPixelFormatType(rawValue: kCVPixelFormatType_32BGRA),
            size: CVImageSize(width: Int(size.width * scale), height: Int(size.height * scale))
        )
        attributes.backing = .ioSurface
        let buffer = try CVMutablePixelBuffer(attributes)
        let renderer = ImageRenderer(content: PictureInPictureTranscriptView(content: content))
        buffer.withUnsafeBuffer { pixelBuffer in
            draw(renderer, into: pixelBuffer)
        }
        return CMReadySampleBuffer(
            CMReadySampleBuffer(
                pixelBuffer: CVReadOnlyPixelBuffer(consume buffer),
                presentationTimeStamp: time
            )
        )
    }

    private static func draw(_ renderer: ImageRenderer<some View>, into pixelBuffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer {
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixelBuffer),
            width: CVPixelBufferGetWidth(pixelBuffer),
            height: CVPixelBufferGetHeight(pixelBuffer),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: ScreenBitmap.colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return
        }
        context.scaleBy(x: scale, y: scale)
        renderer.render(rasterizationScale: scale) { _, draw in
            draw(context)
        }
    }
}
