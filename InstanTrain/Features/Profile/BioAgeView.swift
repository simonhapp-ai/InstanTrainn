import SwiftUI
import InstanTrainKit

/// Five quick questions + training values → transparent bio-age estimate.
struct BioAgeView: View {
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var answers = BioAgeAnswers()
    @State private var birthYear: Int?

    var body: some View {
        let age = birthYear.map { Calendar.current.component(.year, from: .now) - $0 }
        Form {
            if birthYear == nil {
                Section {
                    IntegerField(label: "Geburtsjahr", unit: "", value: birthYear, range: 1920...2015) { birthYear = $0 }
                } footer: {
                    Text("Für die Schätzung brauchen wir dein Alter.")
                }
            }
            BioAgeQuestions(answers: $answers)
            if let age {
                Section {
                    BioAgeResultView(result: estimate(age: age))
                } footer: {
                    Text("Eine grobe Schätzung aus Lebensstil und Trainingswerten – keine medizinische Aussage.")
                }
            }
        }
        .themedList()
        .navigationTitle("Bio-Age")
        .onAppear {
            answers = session.bioAgeStore.load() ?? BioAgeAnswers()
            birthYear = session.profile.birthYear
        }
        .onChange(of: answers) { _, new in session.bioAgeStore.save(new) }
        .onChange(of: birthYear) { _, year in
            if let year, session.profile.birthYear == nil { session.updateProfile { $0.birthYear = year } }
        }
    }

    private func estimate(age: Int) -> BioAgeResult {
        let profile = workout.strengthProfile
        return BioAgeEstimator.estimate(
            age: age, sex: session.profile.sex, answers: answers,
            vo2max: profile.endurance.vo2max, maxPushUps: profile.endurance.benchmarks.maxPushUps,
            bodyMassIndex: BioAgeEstimator.bodyMassIndex(weightKg: session.latestBodyWeight, heightCm: session.profile.heightCm)
        )
    }
}

struct BioAgeQuestions: View {
    @Binding var answers: BioAgeAnswers

    var body: some View {
        Section("5 kurze Fragen") {
            Picker("Rauchst du?", selection: $answers.smoking) {
                ForEach(SmokingStatus.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            Stepper("Schlaf: \(answers.sleepHours.formatted(.number.precision(.fractionLength(1)))) h pro Nacht",
                    value: $answers.sleepHours, in: 3...12, step: 0.5)
            Stepper("Aktive Tage: \(answers.activeDaysPerWeek) pro Woche", value: $answers.activeDaysPerWeek, in: 0...7)
            Picker("Stress im Alltag", selection: $answers.stress) {
                ForEach(StressLevel.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            Stepper("Alkohol: \(answers.alcoholDrinksPerWeek) Getränke pro Woche", value: $answers.alcoholDrinksPerWeek, in: 0...40)
        }
    }
}

struct BioAgeResultView: View {
    let result: BioAgeResult

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(result.estimatedAge)").font(.system(size: 52, weight: .bold, design: .rounded)).monospacedDigit()
                Text("Jahre").font(.title3).foregroundStyle(.secondary)
                Spacer()
                Text(differenceText).font(.headline).foregroundStyle(result.difference <= 0 ? Theme.positive : .orange)
            }
            .accessibilityElement(children: .combine)
            ForEach(result.factors) { factor in
                HStack {
                    Text(factor.label).font(.subheadline)
                    Spacer()
                    Text("\(factor.years > 0 ? "+" : "−")\(abs(factor.years).formatted(.number.precision(.fractionLength(0...1)))) J.")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(factor.years > 0 ? .orange : Theme.positive)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var differenceText: String {
        switch result.difference {
        case ..<0: "\(abs(result.difference)) Jahre jünger"
        case 0: "wie dein Alter"
        default: "\(result.difference) Jahre älter"
        }
    }
}
