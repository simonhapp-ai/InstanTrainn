import AVFoundation
import Foundation
import Observation
import UIKit

/// The profile photo, stored on this device only (Application Support, file protection on).
/// Never synced, never part of analytics. During the onboarding there is no user yet, so the
/// photo waits as "pending" and is adopted by the account that starts afterwards.
@MainActor
@Observable
final class ProfilePhotoStore {
    /// Bumped on every change so views reload the image.
    private(set) var revision = 0
    @ObservationIgnored private let directory: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ProfilePhotos", isDirectory: true)
        self.directory = base
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    private func url(for userId: UUID?) -> URL {
        directory.appendingPathComponent((userId?.uuidString ?? "pending") + ".jpg")
    }

    func hasPhoto(for userId: UUID?) -> Bool {
        let _ = revision
        return FileManager.default.fileExists(atPath: url(for: userId).path)
    }

    func image(for userId: UUID?) -> UIImage? {
        let _ = revision
        return UIImage(contentsOfFile: url(for: userId).path)
    }

    /// Square, max. 600 px, JPEG – enough for an avatar, small on disk.
    func save(_ image: UIImage, for userId: UUID?) {
        guard let data = Self.avatarData(from: image) else { return }
        try? data.write(to: url(for: userId), options: [.atomic, .completeFileProtection])
        revision += 1
    }

    func remove(for userId: UUID?) {
        try? FileManager.default.removeItem(at: url(for: userId))
        revision += 1
    }

    /// The onboarding photo becomes the photo of the account that just started.
    func adoptPending(for userId: UUID) {
        let pending = url(for: nil)
        guard FileManager.default.fileExists(atPath: pending.path) else { return }
        let target = url(for: userId)
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.moveItem(at: pending, to: target)
        revision += 1
    }

    nonisolated static func avatarData(from image: UIImage, size: CGFloat = 600) -> Data? {
        let side = min(image.size.width, image.size.height)
        guard side > 0 else { return nil }
        let scale = min(1, size / side)
        let target = CGSize(width: side * scale, height: side * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            // Centre crop to a square.
            let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: (target.width - drawSize.width) / 2, y: (target.height - drawSize.height) / 2,
                                  width: drawSize.width, height: drawSize.height))
        }
        return rendered.jpegData(compressionQuality: 0.85)
    }
}

/// Camera access for the profile photo (and the barcode scanner).
enum CameraAccess {
    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
    static var status: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .video) }

    static func request() async -> Bool {
        switch status {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }
}
