import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Platform-neutral image helpers (works on iOS, macOS and visionOS without UIKit/AppKit).
nonisolated enum ImageProcessor {

    /// Downscales image data so its longest side is at most `maxPixelSize`,
    /// applies the EXIF orientation, and re-encodes as JPEG.
    static func downscaledJPEG(from data: Data, maxPixelSize: Int, quality: Double = 0.8) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, cgImage, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// The garment's most common palette colours.
    ///
    /// Every pixel is snapped to the nearest palette colour and counted, rather than
    /// averaged — averaging a red/black plaid gives brown, counting gives red + black.
    /// The colour that dominates the photo's border is treated as background and ignored.
    static func dominantColors(of data: Data) -> (primary: ClothingColor, secondary: ClothingColor?)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 64
              ] as CFDictionary),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }

        let width = small.width, height = small.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(small, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }

        func paletteColor(x: Int, y: Int) -> ClothingColor? {
            let i = (y * width + x) * 4
            guard pixels[i + 3] > 128 else { return nil }   // skip transparent cut-out backgrounds
            return ClothingColor.nearest(r: Double(pixels[i]) / 255,
                                         g: Double(pixels[i + 1]) / 255,
                                         b: Double(pixels[i + 2]) / 255)
        }

        // Background = the colour covering most of a thin ring around the edge.
        let ring = max(2, min(width, height) / 16)
        var borderCounts: [ClothingColor: Int] = [:]
        for y in 0..<height {
            for x in 0..<width where x < ring || y < ring || x >= width - ring || y >= height - ring {
                if let color = paletteColor(x: x, y: y) { borderCounts[color, default: 0] += 1 }
            }
        }
        let borderTotal = borderCounts.values.reduce(0, +)
        let background = borderCounts.max { $0.value < $1.value }
            .flatMap { $0.value * 2 >= borderTotal ? $0.key : nil }

        // Count the central 70% of the photo, where the garment usually is.
        var counts: [ClothingColor: Int] = [:]
        for y in (height * 15 / 100)..<(height * 85 / 100) {
            for x in (width * 15 / 100)..<(width * 85 / 100) {
                if let color = paletteColor(x: x, y: y) { counts[color, default: 0] += 1 }
            }
        }
        let total = counts.values.reduce(0, +)
        guard total > 0 else { return nil }

        var garment = counts
        if let background { garment[background] = nil }
        // If removing the background leaves almost nothing, the garment is that colour (e.g. white tee on white).
        if garment.values.reduce(0, +) * 5 < total { garment = counts }

        let ranked = garment.sorted { $0.value > $1.value }
        let garmentTotal = ranked.reduce(0) { $0 + $1.value }
        guard var primary = ranked.first else { return nil }
        // A second colour must cover at least ~12% of the garment to count.
        var secondary = ranked.dropFirst().first.flatMap { $0.value * 8 >= garmentTotal ? $0 : nil }

        // People name a blue/cream plaid "blue", not "gray": when the top colour is a
        // neutral (white/gray/black) and a real colour is close behind, lead with the colour.
        let achromatic: Set<ClothingColor> = [.white, .gray, .black]
        if let second = secondary, achromatic.contains(primary.key), !achromatic.contains(second.key),
           second.value * 10 >= primary.value * 6 {
            (primary, secondary) = (second, primary)
        }
        return (primary.key, secondary?.key)
    }

    static func cgImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

/// Displays stored JPEG data, falling back to a category symbol.
struct ClothingImageView: View {
    let data: Data
    var placeholderSymbol: String = "hanger"

    var body: some View {
        if let cgImage = ImageProcessor.cgImage(from: data) {
            Image(decorative: cgImage, scale: 1)
                .resizable()
                .scaledToFill()
        } else {
            Image(systemName: placeholderSymbol)
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.quaternary)
        }
    }
}
