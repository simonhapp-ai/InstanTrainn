import SwiftUI
import InstanTrainKit

// Every fact the onboarding asks for is visible as a value and can be fixed with one tap –
// spoken, typed or picked, the user always sees what the app understood.

extension OnboardingField {
    /// What the app understood, e.g. "31 Jahre", "182 cm", "Bankdrücken 80 × 5" (nil = still open).
    func valueText(in profile: OnboardingProfile) -> String? {
        switch self {
        case .age: return profile.age.map { "\($0) Jahre" }
        case .sex: return profile.sex?.displayName
        case .height: return profile.heightCm.map { "\(Int($0)) cm" }
        case .weight: return profile.bodyWeightKg.map { "\(SetFormatter.weight($0)) kg" }
        case .sports: return profile.disciplines.isEmpty ? nil : profile.disciplines.map(\.displayName).joined(separator: ", ")
        case .goal: return profile.goal?.displayName
        case .targetWeight: return profile.targetWeightKg.map { "Ziel \(SetFormatter.weight($0)) kg" }
        case .focus: return profile.focus.isEmpty ? nil : profile.focus.map(\.displayName).joined(separator: ", ")
        case .experience: return profile.experience?.quickName
        case .location: return profile.location?.displayName
        case .split: return profile.split?.displayName
        case .days: return profile.daysPerWeek.map { "\($0)× pro Woche" }
        case .minutes: return profile.sessionMinutes.map { "\($0) min" }
        case .equipment:
            guard !profile.equipment.isEmpty else { return nil }
            let names = profile.equipment.map(\.displayName)
            return names.count > 2 ? "\(names.prefix(2).joined(separator: ", ")) +\(names.count - 2)" : names.joined(separator: ", ")
        case .lifts:
            guard let first = profile.benchmarks.first else { return nil }
            let title = ExerciseLibrary.exercise(named: first.exerciseKey)?.title ?? first.exerciseKey
            let more = profile.benchmarks.count > 1 ? " +\(profile.benchmarks.count - 1)" : ""
            return "\(title) \(SetFormatter.weight(first.weightKg)) × \(first.reps)\(more)"
        case .pullUps: return profile.endurance.maxPullUps.map { "\($0) Klimmzüge" }
        case .fiveK: return profile.endurance.fiveKSeconds.map { "5 km in \($0 / 60):\(String(format: "%02d", $0 % 60))" }
        case .pushUps: return profile.endurance.maxPushUps.map { "\($0) Liegestütze" }
        case .plank: return profile.endurance.plankSeconds.map { "Plank \($0 / 60):\(String(format: "%02d", $0 % 60))" }
        case .limitations:
            if !profile.injuries.isEmpty { return profile.injuries.map(\.displayName).joined(separator: ", ") }
            return profile.saysNoLimitations ? "Keine Beschwerden" : nil
        }
    }
}

/// A value chip: green with the value once known, grey with the label while open. Tap = edit.
struct FieldChip: View {
    let field: OnboardingField
    let profile: OnboardingProfile
    let action: () -> Void

    var body: some View {
        let value = field.valueText(in: profile)
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: value == nil ? "plus.circle" : "checkmark.circle.fill")
                Text(value ?? field.label).lineLimit(1)
            }
            .font(.caption.weight(.heavy))
            .foregroundStyle(value == nil ? Color.secondary : Theme.positive)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(value == nil ? Theme.track : Theme.positive.opacity(0.15), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(field.label)
        .accessibilityValue(value ?? "offen")
        .accessibilityHint("Zum Ändern tippen")
    }
}

/// The editor behind a chip. Writes into `overrides` (manual values always win over speech).
struct OnboardingFieldEditor: View {
    let field: OnboardingField
    @Binding var overrides: OnboardingProfile
    /// What is known right now (speech + overrides) – the starting values.
    let current: OnboardingProfile

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }
                    .padding()
            }
            .background(Theme.background)
            .navigationTitle(field.label)
            .navigationBarTitleDisplayMode(.inline)
            .doneButton()
            .onAppear(perform: seedLists)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch field {
        case .age:
            NumberDial(value: intBinding(\.age), range: 14...90, step: 1, unit: "Jahre", start: 30)
        case .sex:
            TileChoice(options: Sex.allCases, title: \.displayName, selection: Binding(
                get: { overrides.sex ?? current.sex }, set: { overrides.sex = $0 }))
        case .height:
            NumberDial(value: binding(\.heightCm), range: 140...215, step: 1, unit: "cm", start: 175)
        case .weight:
            NumberDial(value: binding(\.bodyWeightKg), range: 35...200, step: 0.5, unit: "kg", start: 75)
        case .targetWeight:
            NumberDial(value: binding(\.targetWeightKg), range: 35...200, step: 0.5, unit: "kg", start: current.bodyWeightKg ?? 75)
        case .sports:
            SportPicker(sports: Binding(get: { overrides.disciplines.isEmpty ? current.disciplines : overrides.disciplines },
                                        set: { overrides.disciplines = $0 }))
        case .goal:
            TileChoice(options: OnboardingGoal.allCases, title: \.displayName, selection: Binding(
                get: { overrides.goal ?? current.goal }, set: { overrides.goal = $0 }))
        case .focus:
            FocusPicker(subGoals: Binding(get: { overrides.focus }, set: { overrides.focus = $0 }))
        case .experience:
            TileChoice(options: ExperienceLevel.quickChoices, title: \.quickName, selection: Binding(
                get: { overrides.experience ?? current.experience }, set: { overrides.experience = $0 }))
        case .location:
            TileChoice(options: TrainingLocation.allCases, title: \.displayName, selection: Binding(
                get: { overrides.location ?? current.location }, set: { overrides.location = $0 }))
        case .split:
            SplitPicker(split: Binding(get: { overrides.split ?? current.split }, set: { overrides.split = $0 }), days: current.daysPerWeek ?? 3)
        case .days:
            TileChoice(options: Array(1...6), title: { "\($0)×" }, selection: Binding(
                get: { overrides.daysPerWeek ?? current.daysPerWeek }, set: { overrides.daysPerWeek = $0 }))
        case .minutes:
            MinutesPicker(minutes: Binding(get: { overrides.sessionMinutes ?? current.sessionMinutes ?? 60 },
                                           set: { overrides.sessionMinutes = $0 }))
        case .equipment:
            EquipmentPicker(equipment: Binding(get: { Set(overrides.equipment) },
                                               set: { set in overrides.equipment = AvailableEquipment.allCases.filter(set.contains) }),
                            title: "Was hast du zur Verfügung?")
        case .lifts:
            Text("Ein Satz, den du sauber schaffst, reicht – die App rechnet ihn auf alle Übungen um.")
                .font(.subheadline).foregroundStyle(.secondary)
            ForEach(["Bench Press", "Squat", "Deadlift", "Overhead Press", "Lat Pulldown", "Seated Cable Row", "Barbell Curl", "Triceps Pushdown", "Lateral Raise", "Leg Press"], id: \.self) { key in
                if let exercise = ExerciseLibrary.exercise(named: key) {
                    AnchorRow(exercise: exercise, unit: .kg, benchmark: liftBinding(key, exercise: exercise))
                }
            }
        case .pullUps:
            NumberDial(value: enduranceBinding(\.maxPullUps), range: 0...60, step: 1, unit: "Klimmzüge", start: 5)
        case .pushUps:
            NumberDial(value: enduranceBinding(\.maxPushUps), range: 0...150, step: 1, unit: "Liegestütze", start: 20)
        case .fiveK:
            NumberDial(value: Binding(
                get: { (overrides.endurance.fiveKSeconds ?? current.endurance.fiveKSeconds).map { Double($0) / 60 } },
                set: { overrides.endurance.fiveKSeconds = $0.map { Int(($0 * 60).rounded()) } }),
                       range: 14...60, step: 0.5, unit: "min für 5 km", start: 28)
        case .plank:
            NumberDial(value: enduranceBinding(\.plankSeconds), range: 10...600, step: 10, unit: "Sekunden", start: 60)
        case .limitations:
            FlowLayout(spacing: 8) {
                ChoiceChip(title: "Keine", isSelected: overrides.saysNoLimitations && overrides.injuries.isEmpty) {
                    overrides.injuries = []
                    overrides.saysNoLimitations = true
                }
                ForEach(Injury.allCases) { injury in
                    ChoiceChip(title: injury.displayName, isSelected: overrides.injuries.contains(injury)) {
                        if overrides.injuries.contains(injury) { overrides.injuries.removeAll { $0 == injury } } else { overrides.injuries.append(injury) }
                        overrides.saysNoLimitations = overrides.injuries.isEmpty
                    }
                }
            }
        }
    }

    /// Lists start from what was heard, so editing never loses the spoken entries.
    private func seedLists() {
        if overrides.benchmarks.isEmpty { overrides.benchmarks = current.benchmarks }
        if overrides.focus.isEmpty { overrides.focus = current.focus }
        if overrides.equipment.isEmpty { overrides.equipment = current.equipment }
        if overrides.injuries.isEmpty && !overrides.saysNoLimitations {
            overrides.injuries = current.injuries
            overrides.saysNoLimitations = current.saysNoLimitations
        }
    }

    private func binding(_ path: WritableKeyPath<OnboardingProfile, Double?>) -> Binding<Double?> {
        Binding(get: { overrides[keyPath: path] ?? current[keyPath: path] }, set: { overrides[keyPath: path] = $0 })
    }

    private func intBinding(_ path: WritableKeyPath<OnboardingProfile, Int?>) -> Binding<Double?> {
        Binding(get: { (overrides[keyPath: path] ?? current[keyPath: path]).map(Double.init) },
                set: { overrides[keyPath: path] = $0.map { Int($0.rounded()) } })
    }

    private func enduranceBinding(_ path: WritableKeyPath<EnduranceBenchmarks, Int?>) -> Binding<Double?> {
        Binding(get: { (overrides.endurance[keyPath: path] ?? current.endurance[keyPath: path]).map(Double.init) },
                set: { overrides.endurance[keyPath: path] = $0.map { Int($0.rounded()) } })
    }

    private func liftBinding(_ key: String, exercise: ExerciseDefinition) -> Binding<StrengthBenchmark?> {
        Binding(
            get: {
                overrides.benchmarks.first { $0.exerciseKey == key }
                    .map { StrengthBenchmark(exerciseId: exercise.id, weight: $0.weightKg, reps: $0.reps) }
            },
            set: { value in
                overrides.benchmarks.removeAll { $0.exerciseKey == key }
                if let value { overrides.benchmarks.append(OnboardingBenchmark(exerciseKey: key, weightKg: value.weight, reps: value.reps)) }
            }
        )
    }
}

/// A big number with 3D −/+ keys and direct typing.
struct NumberDial: View {
    @Binding var value: Double?
    let range: ClosedRange<Double>
    let step: Double
    let unit: String
    var start: Double
    @State private var text = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                key("minus") { change(-step) }
                TextField("–", text: $text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .focused($isTyping)
                    .frame(maxWidth: .infinity)
                    .onChange(of: text) { _, typed in
                        guard isTyping else { return }
                        if let number = Double(typed.replacingOccurrences(of: ",", with: ".")), range.contains(number) { value = number }
                    }
                key("plus") { change(step) }
            }
            Text(unit).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            if value != nil {
                Button("Entfernen", role: .destructive) { value = nil; text = "" }
                    .font(.footnote.weight(.semibold))
            }
        }
        .padding(16)
        .cardSurface()
        .onAppear { text = format(value) }
        .onChange(of: value) { _, new in if !isTyping { text = format(new) } }
    }

    private func key(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 52, height: 52)
        }
        .buttonStyle(.tile(corner: 14))
        .accessibilityLabel(symbol == "plus" ? "Mehr" : "Weniger")
    }

    private func change(_ delta: Double) {
        isTyping = false
        let next = min(range.upperBound, max(range.lowerBound, (value ?? start - delta) + delta))
        value = next
    }

    private func format(_ value: Double?) -> String {
        guard let value else { return "" }
        return value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }
}

/// One choice out of a few, as 3D tiles.
struct TileChoice<Option: Hashable>: View {
    let options: [Option]
    let title: (Option) -> String
    @Binding var selection: Option?

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(options, id: \.self) { option in
                ChoiceChip(title: title(option), isSelected: selection == option) { selection = option }
            }
        }
    }
}

/// Sex, age and height – needed for realistic strength estimates and the calorie maths.
struct BasicsFields: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Über dich").font(.headline)
            TileChoice(options: Sex.allCases, title: \.displayName, selection: $draft.sex)
            HStack(spacing: 10) {
                compact("Alter", value: Binding(
                    get: { draft.age.map(Double.init) },
                    set: { draft.birthYear = $0.map { Calendar.current.component(.year, from: .now) - Int($0) } }),
                        range: 14...90, unit: "J.", start: 30)
                compact("Größe", value: $draft.heightCm, range: 140...215, unit: "cm", start: 175)
            }
            Text("Hilft, Startgewichte realistisch zu schätzen.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func compact(_ title: String, value: Binding<Double?>, range: ClosedRange<Double>, unit: String, start: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.heavy)).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Button { value.wrappedValue = max(range.lowerBound, (value.wrappedValue ?? start + 1) - 1) } label: {
                    Image(systemName: "minus").font(.subheadline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 34, height: 34)
                }
                .buttonStyle(.tile(corner: 10)).accessibilityLabel("\(title) verringern")
                Text(value.wrappedValue.map { "\(Int($0))" } ?? "–").font(.title3.weight(.heavy)).monospacedDigit()
                    .frame(maxWidth: .infinity)
                Button { value.wrappedValue = min(range.upperBound, (value.wrappedValue ?? start - 1) + 1) } label: {
                    Image(systemName: "plus").font(.subheadline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 34, height: 34)
                }
                .buttonStyle(.tile(corner: 10)).accessibilityLabel("\(title) erhöhen")
            }
            Text(unit).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .cardSurface(corner: 14)
    }
}
