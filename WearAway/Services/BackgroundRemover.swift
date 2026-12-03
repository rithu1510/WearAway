import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Lifts the garment out of a photo (Vision's foreground instance mask, the same model as
/// "lift subject" in Photos) and places it on a plain white background.
///
/// Clean cut-outs make the wardrobe grid look consistent, stop the colour detector picking up
/// the bed or floor, and give the classifier — and any exported training data — a cleaner input.
/// Returns nil when nothing is found (or Vision can't run, e.g. in the Simulator) so callers
/// keep the original photo.
nonisolated enum BackgroundRemover {

    @concurrent
    static func cutOut(_ imageData: Data) async -> Data? {
        let handler = ImageRequestHandler(imageData)
        do {
            guard let observation = try await handler.perform(GenerateForegroundInstanceMaskRequest()),
                  !observation.allInstances.isEmpty
            else { return nil }

            let masked = try observation.generateMaskedImage(
                for: observation.allInstances, imageFrom: handler, croppedToInstancesExtent: true
            )
            return flattenOnWhite(CIImage(cvPixelBuffer: masked), originalData: imageData)
        } catch {
            return nil
        }
    }

    /// Composites the transparent cut-out onto white with a margin, and encodes it as JPEG.
    private static func flattenOnWhite(_ cutOut: CIImage, originalData: Data) -> Data? {
        let garment = cutOut.extent
        guard garment.width > 32, garment.height > 32 else { return nil }

        // Ignore "subjects" that are only a sliver of the photo — likely a mis-detection.
        if let original = CIImage(data: originalData)?.extent,
           garment.width * garment.height < original.width * original.height * 0.05 {
            return nil
        }

        let margin = max(garment.width, garment.height) * 0.08
        let canvas = garment.insetBy(dx: -margin, dy: -margin)
        let background = CIImage(color: .white).cropped(to: canvas)
        let composite = cutOut.composited(over: background)

        let context = CIContext()
        guard let cgImage = context.createCGImage(composite, from: canvas) else { return nil }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, cgImage, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
