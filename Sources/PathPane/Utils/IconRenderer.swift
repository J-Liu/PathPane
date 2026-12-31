// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

/// Renders icons as fully decoded bitmaps off the main thread.
/// This is necessary for composite system folder icons (Movies, Music, etc.)
/// which have overlays that don't render correctly when just setting NSImage.size.
enum IconRenderer {
    
    /// Convert an NSImage to a fully decoded bitmap at the specified pixel size.
    static func bitmap(_ image: NSImage, pixels: Int) -> NSImage {
        // Check if this is a template image (SF Symbol) - they don't need bitmap conversion
        if image.isTemplate {
            // Just set the size and return
            let sizedImage = NSImage(size: NSSize(width: pixels / 2, height: pixels / 2))
            sizedImage.lockFocus()
            image.draw(in: NSRect(x: 0, y: 0, width: pixels / 2, height: pixels / 2))
            sizedImage.unlockFocus()
            return sizedImage
        }
        
        var rect = NSRect(x: 0, y: 0, width: pixels, height: pixels)
        guard let source = image.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let decoded = decode(source, maxPixels: pixels)
        else { return image }
        return NSImage(cgImage: decoded, size: aspectSize(decoded, points: Double(pixels) / 2))
    }
    
    /// Decode a CGImage to a fully rendered bitmap at the specified max pixel dimension.
    static func decode(_ image: CGImage, maxPixels: Int) -> CGImage? {
        let scale = min(1, Double(maxPixels) / Double(max(image.width, image.height, 1)))
        let width = max(1, Int(Double(image.width) * scale))
        let height = max(1, Int(Double(image.height) * scale))
        guard
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue
            )
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
    
    /// Calculate aspect-ratio-preserving size for a CGImage.
    static func aspectSize(_ image: CGImage, points: Double) -> NSSize {
        let longest = Double(max(image.width, image.height, 1))
        return NSSize(
            width: points * Double(image.width) / longest,
            height: points * Double(image.height) / longest
        )
    }
    
    /// Calculate memory cost for caching.
    static func cost(_ image: NSImage) -> Int {
        guard let rep = image.representations.first else { return 1 }
        return max(1, rep.pixelsWide * rep.pixelsHigh * 4)
    }
}