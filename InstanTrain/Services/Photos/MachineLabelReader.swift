import UIKit
import Vision

/// Reads the printed text of a machine (name plate, brand) from a photo – on the device with Vision.
/// The photo never leaves the phone for this step; only the recognised words are used.
enum MachineLabelReader {
    /// Recognised lines, the most confident first. Empty when nothing readable is on the photo.
    nonisolated static func lines(in image: UIImage) async -> [String] {
        guard let cgImage = image.cgImage else { return [] }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                // Synchronous perform + reading `results` afterwards: exactly one resume, also on errors
                // (a completion handler can fire *and* perform can throw – a double resume crashes).
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["en-US", "de-DE", "it-IT"]
                request.usesLanguageCorrection = true
                let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation)
                guard (try? handler.perform([request])) != nil else {
                    continuation.resume(returning: [])
                    return
                }
                let lines = (request.results ?? [])
                    .compactMap { $0.topCandidates(1).first }
                    .filter { $0.confidence > 0.3 }
                    .sorted { $0.confidence > $1.confidence }
                    .map(\.string)
                continuation.resume(returning: Array(lines.prefix(20)))
            }
        }
    }
}

extension CGImagePropertyOrientation {
    nonisolated init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
