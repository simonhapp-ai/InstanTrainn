import SwiftUI
import InstanTrainKit

/// Front and back layers on one card. The visible layer switches exactly at 90° of the
/// animated angle; the back layer is pre-turned so it never shows mirrored.
struct FlipContainer<Front: View, Back: View>: View, Animatable {
    var angle: Double
    let reduceMotion: Bool
    let front: Front
    let back: Back

    init(angle: Double, reduceMotion: Bool, @ViewBuilder front: () -> Front, @ViewBuilder back: () -> Back) {
        self.angle = angle
        self.reduceMotion = reduceMotion
        self.front = front()
        self.back = back()
    }

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        let normalized = (angle.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let showsFront = normalized < 90 || normalized > 270
        let backness = (1 - cos(normalized * .pi / 180)) / 2   // 0 = front, 1 = back
        ZStack {
            front
                .opacity(reduceMotion ? 1 - backness : (showsFront ? 1 : 0))
                .allowsHitTesting(showsFront)
            back
                .rotation3DEffect(.degrees(reduceMotion ? 0 : 180), axis: (x: 0, y: 1, z: 0))
                .opacity(reduceMotion ? backness : (showsFront ? 0 : 1))
                .allowsHitTesting(!showsFront)
        }
        .rotation3DEffect(.degrees(reduceMotion ? 0 : angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
    }
}
