import CoreImage
import UIKit
import Vision

/// Prepares a machine photo for the AI – on the device, before anything is sent:
/// faces are found with Vision and made unrecognisable (pixelated + blurred, with a generous margin),
/// the photo is scaled down (≤ 1 024 px) and re-encoded as JPEG, which also drops all metadata (GPS).
/// The original stays on the device; nothing of this is stored.
enum PhotoPrivacy {
    nonisolated static let maxSide: CGFloat = 1_024
    /// The edge function accepts at most 400 KB of image data.
    nonisolated static let maxBytes = 380_000

    nonisolated struct Prepared: Sendable {
        var jpeg: Data
        var facesHidden: Int
    }

    nonisolated static func prepareForAI(_ image: UIImage) async -> Prepared? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: prepare(image))
            }
        }
    }

    nonisolated static func prepare(_ image: UIImage) -> Prepared? {
        guard let scaled = upright(image, maxSide: maxSide), let cgImage = scaled.cgImage else { return nil }
        let faces = faceRects(in: cgImage)
        let input = CIImage(cgImage: cgImage)
        var output = input
        for face in faces {
            // Vision: normalised, origin bottom left – the same as Core Image.
            let width = face.width * input.extent.width, height = face.height * input.extent.height
            let rect = CGRect(x: face.minX * input.extent.width, y: face.minY * input.extent.height, width: width, height: height)
                .insetBy(dx: -width * 0.35, dy: -height * 0.45)
                .intersection(input.extent)
            guard !rect.isEmpty else { continue }
            let scale = max(rect.width, rect.height) / 6
            let hidden = input.cropped(to: rect)
                .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: scale, kCIInputCenterKey: CIVector(cgPoint: rect.origin)])
                .clampedToExtent()
                .applyingGaussianBlur(sigma: scale / 2)
                .cropped(to: rect)
            output = hidden.composited(over: output)
        }
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let rendered = context.createCGImage(output, from: input.extent) else { return nil }
        let result = UIImage(cgImage: rendered)
        var quality: CGFloat = 0.7
        var data = result.jpegData(compressionQuality: quality)
        while let current = data, current.count > maxBytes, quality > 0.3 {
            quality -= 0.15
            data = result.jpegData(compressionQuality: quality)
        }
        guard let jpeg = data, jpeg.count <= maxBytes else { return nil }
        return Prepared(jpeg: jpeg, facesHidden: faces.count)
    }

    /// Normalised face rectangles (empty when Vision finds none or fails).
    nonisolated static func faceRects(in cgImage: CGImage) -> [CGRect] {
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
        guard (try? handler.perform([request])) != nil else { return [] }
        return (request.results ?? []).map(\.boundingBox)
    }

    /// Drawn upright and scaled down, so Vision and Core Image see the photo as the user does.
    nonisolated static func upright(_ image: UIImage, maxSide: CGFloat) -> UIImage? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let scale = min(1, maxSide / longest)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
