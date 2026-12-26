import XCTest
import SwiftUI
@testable import InstanTrain

/// Regression: SwiftUI resolves colours on its async render thread. A dynamic colour whose
/// provider is main-actor isolated trips Swift 6's runtime isolation check and kills the app.
final class ThemeTests: XCTestCase {
    @MainActor
    func testDynamicColorsResolveOffTheMainThread() {
        let colors = [Theme.accentEdge, Theme.accentSoft, Theme.positive, Theme.positiveEdge, Theme.gold, Theme.goldEdge,
                      Theme.negative, Theme.negativeEdge, Theme.border, Theme.borderEdge, Theme.track,
                      Theme.cardBackground, Theme.background, Theme.ink,
                      // 3D edges of icons and keys (crashed on 3 Dec 2026 when the provider was main-actor bound).
                      Theme.accent.edge(0.4), Theme.training.edge(), Theme.positive.opacity(0.5).edge(0.2),
                      Theme.bodyInk, Theme.bodyBase].map { UIColor($0) }
        let resolved = expectation(description: "resolved off main")
        DispatchQueue.global(qos: .userInitiated).async {
            for color in colors {
                _ = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
                _ = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            }
            resolved.fulfill()
        }
        wait(for: [resolved], timeout: 5)
        // Light and dark really differ.
        let border = UIColor(Theme.border)
        XCTAssertNotEqual(border.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)),
                          border.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)))
    }
}
