import PhotosUI
import SwiftUI
import InstanTrainKit

/// Colourful but on-palette colours per muscle group – exercises read as pictures, not just text.
extension MuscleGroup {
    var tint: Color {
        switch self {
        case .chest: Theme.accent
        case .back: Theme.training
        case .shoulders: Theme.gold
        case .biceps, .triceps: Theme.feelingDrained
        case .quads, .hamstrings, .glutes, .calves: Theme.positive
        case .core: Theme.feelingStrong
        }
    }
}

extension MuscleGroup {
    /// What the muscle does, for someone who has never read an anatomy book.
    var plainExplanation: String {
        switch self {
        case .chest: "Deine Brust drückt die Arme nach vorn – bei allem, was du wegschiebst."
        case .back: "Dein Rücken zieht dich nach oben und hinten und hält dich aufrecht."
        case .shoulders: "Deine Schultern heben die Arme – nach vorn, zur Seite und über den Kopf."
        case .quads: "Die vorderen Oberschenkel strecken das Knie – beim Aufstehen und Treppensteigen."
        case .hamstrings: "Die hinteren Oberschenkel beugen das Knie und strecken die Hüfte."
        case .glutes: "Dein Po ist dein stärkster Muskel: Er streckt die Hüfte und stabilisiert beim Gehen."
        case .calves: "Deine Waden drücken dich auf die Zehenspitzen – fürs Laufen und Springen."
        case .biceps: "Dein Bizeps beugt den Ellbogen – zum Beispiel beim Tragen einer Tasche."
        case .triceps: "Dein Trizeps streckt den Ellbogen – bei allem, was du hochdrückst."
        case .core: "Dein Rumpf hält dich stabil und schützt den Rücken."
        }
    }

}

extension DetailMuscle {
    /// What the fine muscle does, in plain words (the exercise block explains the main one).
    var plainExplanation: String {
        switch self {
        case .upperChest: "Die obere Brust drückt die Arme schräg nach oben – wie beim Schrägbankdrücken."
        case .midChest: "Deine Brust drückt die Arme nach vorn – bei allem, was du wegschiebst."
        case .lowerChest: "Die untere Brust drückt die Arme nach vorn und unten – zum Beispiel beim Dip."
        case .frontDelts: "Die vordere Schulter hebt die Arme nach vorn und über den Kopf."
        case .sideDelts: "Die seitliche Schulter hebt die Arme zur Seite – sie macht die Schultern breit."
        case .rearDelts: "Die hintere Schulter zieht die Arme nach hinten und hält die Schultern gerade."
        case .biceps: "Dein Bizeps beugt den Ellbogen – zum Beispiel beim Tragen einer Tasche."
        case .triceps: "Dein Trizeps streckt den Ellbogen – bei allem, was du hochdrückst."
        case .forearms: "Die Unterarme halten fest – sie sind dein Griff."
        case .abs: "Der gerade Bauch rollt den Oberkörper ein und hält dich stabil."
        case .obliques: "Der seitliche Bauch dreht und stabilisiert deinen Oberkörper."
        case .quads: "Die vorderen Oberschenkel strecken das Knie – beim Aufstehen und Treppensteigen."
        case .adductors: "Die Adduktoren ziehen die Beine zusammen und stabilisieren die Knie."
        case .shins: "Das Schienbein hebt die Fußspitze an."
        case .upperTraps: "Der obere Trapez hebt die Schultern und hält schwere Lasten."
        case .midBack: "Der mittlere Rücken zieht die Schulterblätter zusammen – für eine gerade Haltung."
        case .lats: "Der Latissimus zieht die Arme nach unten und hinten – er macht den Rücken breit."
        case .lowerBack: "Der untere Rücken hält deine Wirbelsäule gerade, wenn du dich vorbeugst."
        case .glutes: "Dein Po ist dein stärkster Muskel: Er streckt die Hüfte und stabilisiert beim Gehen."
        case .hamstrings: "Die hinteren Oberschenkel beugen das Knie und strecken die Hüfte."
        case .calves: "Deine Waden drücken dich auf die Zehenspitzen – fürs Laufen und Springen."
        }
    }
}

extension ExerciseDefinition {
    /// Main fine muscles first (body-map order), then helpers – for the chips and the explanation.
    var trainedMuscles: (main: [DetailMuscle], helpers: [DetailMuscle]) {
        let trained = DetailMuscle.trained(by: self)
        return (DetailMuscle.allCases.filter(trained.main.contains), DetailMuscle.allCases.filter(trained.helpers.contains))
    }

    /// The explanation of the main muscle in plain words.
    var plainExplanation: String { trainedMuscles.main.first?.plainExplanation ?? muscleGroup.plainExplanation }
}

extension Equipment {
    /// "Wo/womit" in the exercise block.
    var whereText: String {
        switch self {
        case .barbell: "Mit der Langhantel"
        case .dumbbell: "Mit Kurzhanteln"
        case .machine: "An der Maschine"
        case .cable: "Am Kabelzug"
        case .bodyweight: "Mit deinem Körpergewicht"
        case .other: "Mit Zubehör"
        }
    }

    var symbol: String {
        switch self {
        case .barbell: "line.3.horizontal"
        case .dumbbell: "dumbbell.fill"
        case .machine: "gearshape.fill"
        case .cable: "cable.connector"
        case .bodyweight: "figure.stand"
        case .other: "shippingbox.fill"
        }
    }
}

extension ExerciseDefinition {
    /// The figure symbol for the 3D icon, by movement (SF Symbols have no bench press – the colour of
    /// the muscle group and the equipment badge tell exercises of one movement apart).
    var iconSymbol: String {
        switch movementPattern {
        case .horizontalPush, .inclinePush, .chestFly: "dumbbell.fill"
        case .verticalPush: "figure.strengthtraining.traditional"
        case .verticalPull: "figure.climbing"
        case .horizontalPull, .rearDeltFly: "figure.rower"
        case .squat, .lunge, .kneeExtension: "figure.strengthtraining.functional"
        case .hinge, .hipExtension, .kneeFlexion: "figure.cross.training"
        case .calfRaise: "figure.stairs"
        case .elbowFlexion, .elbowExtension: "dumbbell.fill"
        case .shoulderAbduction: "figure.arms.open"
        case .coreFlexion, .antiExtension: "figure.core.training"
        default: symbol
        }
    }

    /// Equipment badge on the icon (none when the symbol already shows it).
    var iconBadge: String? {
        if iconSymbol == "dumbbell.fill" && equipment == .dumbbell { return nil }
        return equipment == .other ? nil : equipment.symbol
    }
}

/// The 3D icon of an exercise: figure by movement, colour by muscle group, equipment badge.
struct ExerciseIcon: View {
    let exercise: ExerciseDefinition
    var size: CGFloat = 48

    var body: some View {
        IconTile(symbol: exercise.iconSymbol, tint: exercise.muscleGroup.tint, size: size, badge: exercise.iconBadge)
    }
}

/// The athlete with the muscles an exercise trains – the body map's figure in the comic style (bold
/// ink outlines), in the usual colours: main muscles brand orange, helpers lighter, the rest neutral.
/// Seen from the side that shows the main muscles, zoomed to the upper or lower body.
struct MuscleGroupGraphic: View {
    let exercise: ExerciseDefinition

    private var trained: (main: Set<DetailMuscle>, helpers: Set<DetailMuscle>) { DetailMuscle.trained(by: exercise) }

    /// The visible part of the figure (fractions of its height).
    private var band: ClosedRange<CGFloat> {
        let zones = trained.main.map { BodyZone.zone(of: $0).isUpperBody }
        if zones.allSatisfy({ $0 }) { return 0...0.56 }
        if zones.allSatisfy({ !$0 }) { return 0.40...1 }
        return 0...1
    }

    var body: some View {
        let trained = trained
        GeometryReader { proxy in
            let size = AthleteGeometry.size
            let band = band
            let scale = min(proxy.size.height / ((band.upperBound - band.lowerBound) * size.height), proxy.size.width / size.width)
            DetailFigure(side: DetailMuscle.side(showing: trained.main), color: { color($0, trained) },
                         selected: nil, focus: nil, style: .comic)
                .frame(width: size.width * scale, height: size.height * scale)
                .offset(y: -band.lowerBound * size.height * scale
                            + max(0, proxy.size.height - (band.upperBound - band.lowerBound) * size.height * scale) / 2)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                .clipped()
        }
        .accessibilityElement()
        .accessibilityLabel(label(trained))
    }

    private func color(_ muscle: DetailMuscle, _ trained: (main: Set<DetailMuscle>, helpers: Set<DetailMuscle>)) -> Color {
        if trained.main.contains(muscle) { return Theme.accent }
        if trained.helpers.contains(muscle) { return Theme.accent.opacity(0.4) }
        return Theme.bodyBase
    }

    private func label(_ trained: (main: Set<DetailMuscle>, helpers: Set<DetailMuscle>)) -> String {
        let main = trained.main.map(\.displayName).sorted().joined(separator: ", ")
        let helpers = trained.helpers.map(\.displayName).sorted().joined(separator: ", ")
        return "Trainiert: \(main)" + (helpers.isEmpty ? "" : ". Hilft mit: \(helpers)")
    }
}

/// The picture of an exercise: the user's own photo of the machine/setup, otherwise its 3D icon.
struct ExerciseImage: View {
    let exercise: ExerciseDefinition
    var corner: CGFloat = 16
    var symbolScale: CGFloat = 0.42
    @Environment(SessionServices.self) private var session

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                if let photo = session.exercisePhotos.image(for: exercise.id) {
                    Image(uiImage: photo).resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                } else {
                    exercise.muscleGroup.tint.opacity(0.12)
                    ExerciseIcon(exercise: exercise, size: max(24, side * symbolScale * 1.6))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        }
        .accessibilityHidden(true)
    }
}

/// Small square picture for lists and the plan.
struct ExerciseThumb: View {
    let exercise: ExerciseDefinition
    var size: CGFloat = 40
    @Environment(SessionServices.self) private var session

    var body: some View {
        if session.exercisePhotos.hasPhoto(for: exercise.id) {
            ExerciseImage(exercise: exercise, corner: size * 0.28)
                .frame(width: size, height: size)
                .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).strokeBorder(Theme.border, lineWidth: 1.5))
        } else {
            ExerciseIcon(exercise: exercise, size: size)
        }
    }
}
