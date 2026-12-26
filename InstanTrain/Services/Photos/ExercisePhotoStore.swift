import Foundation
import Observation
import UIKit

/// Photos of exercises and machines ("so sieht die Maschine in meinem Gym aus"), one per exercise,
/// plus the setup of the machine ("Life Fitness · Sitz 4"). Stored on this device only (Application
/// Support, file protection on) – the exercise itself is saved by name, photo and setup only help to
/// recognise it next time. Never synced, never in analytics.
@MainActor
@Observable
final class ExercisePhotoStore {
    /// Bumped on every change so views reload their images.
    private(set) var revision = 0
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private var cache: [UUID: UIImage] = [:]
    @ObservationIgnored private var setups: [UUID: String] = [:]

    init(userId: UUID, baseDirectory: URL? = nil) {
        let base = baseDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ExercisePhotos", isDirectory: true)
        directory = base.appendingPathComponent(userId.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: setupsURL), let saved = try? JSONDecoder().decode([UUID: String].self, from: data) {
            setups = saved
        }
    }

    private var setupsURL: URL { directory.appendingPathComponent("setups.json") }

    /// Brand/model and settings of the machine, as said or printed ("Life Fitness · Sitz 4").
    func setup(for exerciseId: UUID) -> String? {
        let _ = revision
        return setups[exerciseId]
    }

    func setSetup(_ text: String?, for exerciseId: UUID) {
        let clean = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        setups[exerciseId] = clean?.isEmpty == false ? String(clean!.prefix(60)) : nil
        if let data = try? JSONEncoder().encode(setups) {
            try? data.write(to: setupsURL, options: [.atomic, .completeFileProtection])
        }
        revision += 1
    }

    private func url(for exerciseId: UUID) -> URL { directory.appendingPathComponent(exerciseId.uuidString + ".jpg") }

    func hasPhoto(for exerciseId: UUID) -> Bool {
        let _ = revision
        return cache[exerciseId] != nil || FileManager.default.fileExists(atPath: url(for: exerciseId).path)
    }

    func image(for exerciseId: UUID) -> UIImage? {
        let _ = revision
        if let cached = cache[exerciseId] { return cached }
        guard let image = UIImage(contentsOfFile: url(for: exerciseId).path) else { return nil }
        cache[exerciseId] = image
        return image
    }

    /// Longest side max. 1 200 px, JPEG – sharp enough for a machine, small on disk.
    func save(_ image: UIImage, for exerciseId: UUID) {
        guard let data = Self.photoData(from: image) else { return }
        try? data.write(to: url(for: exerciseId), options: [.atomic, .completeFileProtection])
        cache[exerciseId] = UIImage(data: data)
        revision += 1
    }

    func remove(for exerciseId: UUID) {
        try? FileManager.default.removeItem(at: url(for: exerciseId))
        cache[exerciseId] = nil
        revision += 1
    }

    /// Account deletion / sign-out of a local profile: all photos of this user.
    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        cache = [:]
        setups = [:]
        revision += 1
    }

    nonisolated static func photoData(from image: UIImage, maxSide: CGFloat = 1_200) -> Data? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let scale = min(1, maxSide / longest)
        let target = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return rendered.jpegData(compressionQuality: 0.8)
    }
}
