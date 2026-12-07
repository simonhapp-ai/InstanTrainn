import Foundation

/// "Warum sieht mein Plan so aus?" – a deterministic explanation of a plan: the split, the exercise
/// choice, sets/reps/rest and the weekly volume per muscle, each with the rule (and its source)
/// the generator follows. Shown behind the "?" in the plan overview.
public struct PlanExplanation: Hashable, Sendable {
    public struct Section: Hashable, Sendable, Identifiable {
        public var id: String { title }
        public var title: String
        public var symbol: String
        public var points: [String]
    }

    /// Weekly hard sets of one muscle against the target range (fractional counting).
    public struct MuscleRow: Hashable, Sendable, Identifiable {
        public var id: MuscleGroup { muscle }
        public var muscle: MuscleGroup
        public var sets: Double
        public var target: ClosedRange<Double>
        public var isMajor: Bool

        public var status: Status {
            if sets < target.lowerBound - 0.5 { return .below }
            if sets > target.upperBound + 1 { return .above }
            return .inRange
        }

        public enum Status: Sendable { case below, inRange, above }
    }

    public var sections: [Section]
    public var muscles: [MuscleRow]
    public var target: ClosedRange<Double>
    /// The studies behind the rules (short citations).
    public var sources: [String]

    public static let sourceList = [
        "ACSM Position Stand 2026: Resistance Training Prescription for Muscle Function, Hypertrophy, and Physical Performance in Healthy Adults (Med Sci Sports Exerc)",
        "Pelland et al. 2024/25: Dose-Response von Wochenvolumen und Frequenz (Meta-Regression, Sports Med)",
        "Robinson et al. 2024: Nähe zum Muskelversagen, Kraft und Hypertrophie (Meta-Regression, Sports Med 54)",
        "Nuzzo et al. 2024: Wiederholungen bei % des 1RM (Meta-Regression, Sports Med 54:303)",
        "Schoenfeld et al. 2021: Loading Recommendations for Muscle Strength, Hypertrophy, and Local Endurance (Sports 9:32)",
    ]

    public static func make(
        plan: TrainingPlan, experience: ExperienceLevel?, phase: GoalPhase = .maintenance,
        library: [ExerciseDefinition] = ExerciseLibrary.exercises
    ) -> PlanExplanation {
        let index = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let level = experience ?? .underOneYear
        let target = MuscleVolume.weeklyTarget(for: level, phase: phase)
        let strengthDays = plan.days.filter { !$0.workout.exercises.isEmpty }
        let planned = strengthDays.flatMap(\.workout.exercises)
        let volume = MuscleVolume.total(planned.compactMap { item in index[item.exerciseId].map { (exercise: $0, sets: item.sets) } })

        var sections: [Section] = []

        // 1. Structure.
        var structure: [String] = []
        if plan.isSelfBuilt {
            structure.append("Du hast den Plan selbst gebaut – die App ändert ihn nie von allein. Unten siehst du, wie er nach den Richtwerten dasteht.")
        } else {
            let days = strengthDays.count
            switch days {
            case ...0: break
            case 1: structure.append("1 Krafttag pro Woche: ein Ganzkörpertraining, damit jeder große Muskel trainiert wird.")
            case 2, 3: structure.append("\(days) Krafttage: Ganzkörper bzw. Ober-/Unterkörper, so trifft jeder große Muskel **zweimal pro Woche** einen Reiz – das ist die Basis-Empfehlung (ACSM 2026).")
            default: structure.append("\(days) Krafttage: Die Muskelgruppen sind auf die Tage verteilt (\(plan.split?.displayName ?? "Split nach deiner Erfahrung")), jeder Muskel kommt trotzdem etwa zweimal pro Woche dran.")
            }
            structure.append("Zwischen den Tagen liegt möglichst ein Ruhetag oder ein anderer Muskelschwerpunkt – Wachstum passiert in der Erholung.")
        }
        if plan.sports.contains(where: { $0 != .strength }) {
            structure.append("Ausdauer- und Sporttage sind nach Priorität deiner Sportarten verteilt; dieselbe Belastung kommt nie zweimal hintereinander.")
        }
        if plan.location == .park {
            structure.append("Calisthenics-Park: nur Klimmzugstange, Barren und dein Körpergewicht – schwerer wird es über Hebel und Varianten statt über Scheiben.")
        }
        sections.append(Section(title: "Aufbau der Woche", symbol: "calendar", points: structure))

        var shape = ["**\(phase.displayName):** \(phase.planText)"]
        switch plan.style {
        case .volume:
            shape.append("**Volumen:** mehrere Arbeitssätze mit 1–3 Wiederholungen Reserve – gut planbar und erholungsfreundlich.")
        case .fewToFailure:
            shape.append("**Wenige Sätze bis zum Versagen:** nach dem Aufwärmen ein Topsatz bis zum Versagen, dann ein Back-off-Satz etwa 10 % leichter. Weniger Sätze reichen, weil jeder Satz maximal fordert (Robinson 2024). Kniebeuge und Kreuzheben mit 1 Wdh. Reserve.")
        }
        sections.append(Section(title: "Phase & Stil", symbol: "slider.horizontal.3", points: shape))

        // 2. Exercise choice.
        var choice: [String] = []
        let compounds = planned.filter { index[$0.exerciseId]?.isCompound == true }.count
        if !planned.isEmpty {
            choice.append("\(compounds) von \(planned.count) Übungen sind Grundübungen (mehrere Gelenke) – sie trainieren viel Muskulatur pro Satz und kommen **zuerst**, solange du frisch bist.")
            choice.append("Danach folgen Isolationsübungen für Muskeln, die die Grundübungen nur mittrainieren (z. B. Seitheben, Curls), Core am Ende.")
        }
        if !plan.isSelfBuilt {
            choice.append("Ausgewählt wird nur, was mit deiner Ausstattung (\(plan.location.displayName)) geht; Übungen, die du schon kennst oder bevorzugst, haben Vorrang.")
            choice.append("Maschinen, freie Gewichte oder Körpergewicht wirken laut aktueller Studienlage ähnlich gut – entscheidend ist, dass du die Übung sauber und gern machst.")
        }
        if !choice.isEmpty { sections.append(Section(title: "Übungsauswahl", symbol: "figure.strengthtraining.traditional", points: choice)) }

        // 3. Sets, reps, rest.
        var dose: [String] = []
        if !planned.isEmpty {
            let setsPerExercise = Set(planned.map(\.sets)).sorted()
            dose.append("**\(setsPerExercise.map(String.init).joined(separator: "–")) Sätze pro Übung** – für Kraft reichen 2–3 Sätze, für Muskelaufbau zählt vor allem die Summe pro Woche.")
            let heavy = planned.contains { $0.repMax <= 6 }
            if heavy {
                dose.append("**4–6 Wiederholungen** bei den Hauptübungen: Für Maximalkraft sind schwere Gewichte (≈ 80 % und mehr vom 1RM) am wirksamsten.")
            }
            if planned.contains(where: { $0.repMin >= 6 && $0.repMax <= 12 }) {
                dose.append("**6–12 Wiederholungen** bei Grundübungen: schwer genug für Kraft, genug Wiederholungen für Muskelaufbau.")
            }
            if planned.contains(where: { $0.repMax >= 13 }) {
                dose.append("**Bis 15+ Wiederholungen** bei Isolations- und Ausdauerübungen: Muskeln wachsen mit 6 bis 30 Wiederholungen ähnlich, solange der Satz nah am Muskelversagen endet.")
            }
            dose.append("Beende Sätze mit **1–3 Wiederholungen im Tank (RIR)**: Je näher am Versagen, desto mehr Wachstum – für Kraft ist es fast egal, wie nah du rangehst.")
            let rests = planned.compactMap(\.restSeconds)
            if let longest = rests.max(), let shortest = rests.min() {
                dose.append("**Pausen \(Self.duration(shortest))–\(Self.duration(longest))**: lang bei schweren Grundübungen, damit der nächste Satz wieder voll geht; kürzer bei Isolation.")
            }
        }
        if !dose.isEmpty { sections.append(Section(title: "Sätze, Wiederholungen, Pausen", symbol: "repeat", points: dose)) }

        // 4. Volume summary.
        let majors = MuscleVolume.majorMuscles
        let rows = MuscleGroup.allCases.compactMap { muscle -> MuscleRow? in
            let sets = volume[muscle] ?? 0
            guard sets > 0 || majors.contains(muscle) else { return nil }
            return MuscleRow(muscle: muscle, sets: sets, target: target, isMajor: majors.contains(muscle))
        }
        var volumePoints = ["Richtwert für dich (\(level.displayName)): **\(Int(target.lowerBound))–\(Int(target.upperBound)) harte Sätze pro Muskel und Woche**. Ab etwa 18–20 Sätzen bringt jeder weitere Satz kaum noch etwas."]
        volumePoints.append("Gezählt wird fair: ein Satz voll für den Hauptmuskel, halb für mithelfende Muskeln.")
        let low = rows.filter { $0.isMajor && $0.status == .below }.map(\.muscle.displayName)
        if !low.isEmpty {
            volumePoints.append("Unter dem Richtwert: \(low.joined(separator: ", ")). \(plan.isSelfBuilt ? "Eine Übung mehr für diese Muskeln würde helfen." : "Mehr passt in deine Trainingszeit nicht – mehr Minuten oder ein Tag mehr würden helfen.")")
        }
        sections.append(Section(title: "Wochenvolumen", symbol: "chart.bar.fill", points: volumePoints))

        return PlanExplanation(sections: sections, muscles: rows, target: target, sources: sourceList)
    }

    static func duration(_ seconds: Int) -> String {
        seconds >= 120 && seconds % 60 == 0 ? "\(seconds / 60) min"
            : seconds >= 60 ? String(format: "%d:%02d min", seconds / 60, seconds % 60) : "\(seconds) s"
    }
}

extension PlanExplanation: Identifiable {
    public var id: Int { hashValue }
}
