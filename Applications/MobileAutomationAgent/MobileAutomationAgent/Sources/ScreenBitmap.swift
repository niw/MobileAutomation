//
//  ScreenBitmap.swift
//  MobileAutomationAgent
//
//  Created by Yoshimasa Niwa on 12/26/26.
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// An upright screenshot as RGBA pixels, in the grid that the model uses for
/// coordinates.
struct ScreenBitmap: Equatable {
    static let bytesPerPixel = 4
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    var width: Int
    var height: Int
    var pixels: Data

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        pixels = Data(count: width * height * Self.bytesPerPixel)
    }

    func jpegData(quality: Double) -> Data? {
        let data = NSMutableData()
        guard let provider = CGDataProvider(data: pixels as CFData),
              let image = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 8 * Self.bytesPerPixel,
                  bytesPerRow: width * Self.bytesPerPixel,
                  space: Self.colorSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              ),
              let destination = CGImageDestinationCreateWithData(
                  data,
                  UTType.jpeg.identifier as CFString,
                  1,
                  nil
              )
        else {
            return nil
        }
        let properties = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Whether `other` looks the same around `point`. Ignores a few differing
    /// pixels, such as a blinking caret, and the area under `pointers`, where
    /// the pointer is drawn into the screenshot.
    func matches(_ other: ScreenBitmap, around point: CGPoint, ignoring pointers: [CGPoint]) -> Bool {
        guard width == other.width, height == other.height else {
            return false
        }
        let radius = 32
        let pointerRadius: CGFloat = 20
        let colorTolerance = 84
        let maxDifferentRatio = 0.02

        let centerX = Int(point.x)
        let centerY = Int(point.y)
        let columns = max(0, centerX - radius) ..< min(width, centerX + radius)
        let rows = max(0, centerY - radius) ..< min(height, centerY + radius)
        guard !columns.isEmpty, !rows.isEmpty else {
            return false
        }
        var comparedCount = 0
        var differentCount = 0
        pixels.withUnsafeBytes { pixels in
            other.pixels.withUnsafeBytes { otherPixels in
                for row in rows {
                    for column in columns {
                        let isUnderPointer = pointers.contains { pointer in
                            hypot(CGFloat(column) - pointer.x, CGFloat(row) - pointer.y) < pointerRadius
                        }
                        if isUnderPointer {
                            continue
                        }
                        comparedCount += 1
                        let offset = (row * width + column) * Self.bytesPerPixel
                        var difference = 0
                        for channel in 0 ..< 3 {
                            difference += abs(
                                Int(pixels[offset + channel]) - Int(otherPixels[offset + channel])
                            )
                        }
                        if difference > colorTolerance {
                            differentCount += 1
                        }
                    }
                }
            }
        }
        return Double(differentCount) <= Double(comparedCount) * maxDifferentRatio
    }
}
