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

    private struct State {
        var frame: Frame?
        var fingerprint: UInt64?
        var lastChange: ContinuousClock.Instant?
    }

    private let state = Mutex(State())

    /// When a frame last differed from the one before it.
    var lastChange: ContinuousClock.Instant? {
        state.withLock { $0.lastChange }
    }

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
        let fingerprint = Self.fingerprint(of: pixelBuffer)
        state.withLock { state in
            if state.fingerprint != fingerprint {
                state.lastChange = .now
            }
            state.frame = frame
            state.fingerprint = fingerprint
        }
    }

    /// Hashes every eighth row of the first plane, which is the luma plane in
    /// the default pixel format.
    private static func fingerprint(of pixelBuffer: CVPixelBuffer) -> UInt64 {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer {
            CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly)
        }
        let isPlanar = CVPixelBufferIsPlanar(pixelBuffer)
        let baseAddress = isPlanar
            ? CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0)
            : CVPixelBufferGetBaseAddress(pixelBuffer)
        guard let baseAddress else {
            return 0
        }
        let bytesPerRow = isPlanar
            ? CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
            : CVPixelBufferGetBytesPerRow(pixelBuffer)
        // The rest of each row is padding with undefined content.
        let rowBytes = min(bytesPerRow, CVPixelBufferGetWidth(pixelBuffer) * (isPlanar ? 1 : 4))
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for row in stride(from: 0, to: CVPixelBufferGetHeight(pixelBuffer), by: 8) {
            let rowAddress = baseAddress + row * bytesPerRow
            for offset in stride(from: 0, to: rowBytes - 7, by: 8) {
                let word = rowAddress.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
                hash = (hash ^ word) &* 0x100_0000_01B3
                hash ^= hash >> 32
            }
        }
        return hash
    }

    /// Renders the most recent frame upright, or returns `nil` when no frame has
    /// arrived yet.
    func render(scale: CGFloat) -> ScreenBitmap? {
        guard let frame = state.withLock({ $0.frame }) else {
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
        var bitmap = ScreenBitmap(width: Int(bounds.width), height: Int(bounds.height))
        let rowBytes = bitmap.width * ScreenBitmap.bytesPerPixel
        bitmap.pixels.withUnsafeMutableBytes { buffer in
            guard let baseAddress = buffer.baseAddress else {
                return
            }
            context.render(
                image,
                toBitmap: baseAddress,
                rowBytes: rowBytes,
                bounds: bounds,
                format: .RGBA8,
                colorSpace: ScreenBitmap.colorSpace
            )
        }
        return bitmap
    }
}
#endif
