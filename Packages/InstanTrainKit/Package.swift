// swift-tools-version: 6.0
import PackageDescription

/// InstanTrainKit holds everything that is pure domain logic:
/// models, deterministic engines (history, progression, conversion,
/// recommendation, nutrition), the seeded exercise library and the
/// small value types shared between the app and its widget extension.
/// It has no UI and no network code, so it can be tested with `swift test`.
let package = Package(
    name: "InstanTrainKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "InstanTrainKit", targets: ["InstanTrainKit"])
    ],
    targets: [
        .target(
            name: "InstanTrainKit",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "InstanTrainKitTests",
            dependencies: ["InstanTrainKit"]
        )
    ]
)
