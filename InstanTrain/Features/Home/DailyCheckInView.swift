import SwiftUI
import InstanTrainKit

extension Feeling {
    var color: Color {
        switch self {
        case .sick: Theme.feelingSick
        case .drained: Theme.feelingDrained
        case .tired: Theme.feelingTired
        case .normal: Theme.feelingNormal
        case .strong: Theme.feelingStrong
        }
    }
}

extension Recovery.Level {
    /// Short label for the capsule in "Dein Tag".
    var shortName: String {
        switch self {
        case .good: "Gut erholt"
        case .okay: "Okay"
        case .low: "Etwas müde"
        case .rest: "Pause"
        }
    }

    var color: Color {
        switch self {
        case .good: Theme.feelingStrong
        case .okay: Theme.feelingNormal
        case .low: Theme.feelingTired
        case .rest: Theme.feelingDrained
        }
    }
}

/// "Wie geht's dir heute?" – the daily check-in on the first open of a day. One swipe on a big
/// colour slider (krank … kraftvoll), optionally the food status. Counts for the streak on free
/// days; "krank" turns a training day into a rest day.
struct DailyCheckInView: View {
    @Environment(SessionServices.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var feeling: Feeling = .normal
    @State private var food: FoodStatus?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Wie geht's dir heute?").font(.largeTitle.bold()).tracking(-0.5)
                        Text(subtitle).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    FeelingSlider(feeling: $feeling)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Und das Essen heute? (optional)").font(.headline)
                        HStack(spacing: 8) {
                            ForEach(FoodStatus.allCases) { status in
                                ChoiceChip(title: status.displayName, isSelected: food == status) {
                                    food = food == status ? nil : status
                                }
                            }
                        }
                    }
                    Button { save() } label: { Text("Passt so") }
                        .buttonStyle(.primary)
                }
                .padding()
            }
            .background(Theme.background)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Später") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Fertig", action: save) }
            }
            .onAppear {
                if let existing = session.checkIn() {
                    feeling = existing.feeling
                    food = existing.food
                }
            }
        }
        .presentationDetents([.large])
    }

    private var subtitle: String {
        session.streakDay().planned
            ? "Heute steht Training an – wenn du krank bist, wird es ein Ruhetag und deine Serie bleibt."
            : "Ein Wisch genügt – das hält deine Serie am Leben und hilft bei der Regeneration."
    }

    private func save() {
        session.saveCheckIn(feeling: feeling, food: food)
        dismiss()
    }
}

/// A big slider with five colour steps: krank (dark red) · sehr schlapp · bisschen müde · normal ·
/// kraftvoll (dark green). Drag or tap; VoiceOver adjusts it like a slider.
struct FeelingSlider: View {
    @Binding var feeling: Feeling
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let thumb: CGFloat = 60
    private let height: CGFloat = 72

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: feeling.symbol)
                Text(feeling.displayName)
            }
            .font(.title.weight(.heavy))
            .foregroundStyle(feeling.color)
            .frame(maxWidth: .infinity)
            .contentTransition(.opacity)

            GeometryReader { proxy in
                let index = CGFloat(feeling.rawValue - 1)
                let step = (proxy.size.width - height) / 4
                ZStack(alignment: .leading) {
                    Capsule().fill(feeling.color.opacity(0.18))
                    Capsule().fill(feeling.color).frame(width: height + index * step)
                    ForEach(Feeling.allCases) { level in
                        Circle().fill(level.rawValue - 1 <= Int(index) ? Color.white.opacity(0.7) : level.color)
                            .frame(width: 10, height: 10)
                            .offset(x: height / 2 - 5 + CGFloat(level.rawValue - 1) * step)
                    }
                    Circle().fill(Theme.cardBackground)
                        .overlay(Circle().strokeBorder(feeling.color, lineWidth: 4))
                        .overlay(Image(systemName: feeling.symbol).font(.title3.weight(.heavy)).foregroundStyle(feeling.color))
                        .frame(width: thumb, height: thumb)
                        .offset(x: (height - thumb) / 2 + index * step)
                }
                .frame(height: height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    let position = Int(((value.location.x - height / 2) / max(step, 1)).rounded())
                    select(Feeling(rawValue: max(0, min(4, position)) + 1) ?? .normal)
                })
            }
            .frame(height: height)

            HStack {
                Text("Krank")
                Spacer()
                Text("Kraftvoll")
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
        .sensoryFeedback(.selection, trigger: feeling)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wie geht's dir heute?")
        .accessibilityValue(feeling.displayName)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: select(Feeling(rawValue: min(5, feeling.rawValue + 1)) ?? feeling)
            case .decrement: select(Feeling(rawValue: max(1, feeling.rawValue - 1)) ?? feeling)
            @unknown default: break
            }
        }
    }

    private func select(_ next: Feeling) {
        guard next != feeling else { return }
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) { feeling = next }
    }
}

/// The month behind the streak badge: which days counted (flame), training (blue) and sick days.
struct StreakCalendarView: View {
    @Environment(SessionServices.self) private var session
    @State private var month = Date.now

    var body: some View {
        let calendar = Calendar.current
        let streak = session.dailyStreak()
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Card {
                        HStack(spacing: 12) {
                            Image(systemName: "flame.fill").font(.largeTitle).foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(streak.count) \(streak.count == 1 ? "Tag" : "Tage") in Folge").font(.title2.weight(.heavy))
                                Text(DailyStreak.todo(for: session.streakDay()).map { "Heute noch: \($0)" } ?? "Heute gezählt")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        Text("Trainingstage zählen mit dem kompletten Training, freie Tage mit dem Check-in. Krank zählt als Ruhetag.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Card {
                        HStack {
                            Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 36, height: 32) }
                                .buttonStyle(.tile(corner: 10)).accessibilityLabel("Vorheriger Monat")
                            Spacer()
                            Text(month.formatted(.dateTime.month(.wide).year().locale(DateText.locale))).font(.headline)
                            Spacer()
                            Button { shift(1) } label: { Image(systemName: "chevron.right").frame(width: 36, height: 32) }
                                .buttonStyle(.tile(corner: 10)).accessibilityLabel("Nächster Monat")
                                .disabled(calendar.isDate(month, equalTo: .now, toGranularity: .month))
                        }
                        let days = monthDays(calendar: calendar)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 8) {
                            ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) { Text($0).font(.caption2.weight(.heavy)).foregroundStyle(.secondary) }
                            ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                                if let day { dayCell(day, calendar: calendar) } else { Color.clear.frame(height: 40) }
                            }
                        }
                        HStack(spacing: 14) {
                            legend("flame.fill", Theme.accent, "gezählt")
                            legend("circle.fill", Theme.training, "Training")
                            legend("thermometer.medium", Theme.feelingSick, "krank")
                        }
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Deine Serie")
            .navigationBarTitleDisplayMode(.inline)
            .doneButton()
        }
    }

    private func shift(_ months: Int) {
        month = Calendar.current.date(byAdding: .month, value: months, to: month) ?? month
    }

    private func monthDays(calendar: Calendar) -> [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        let leading = TrainingPlan.weekday(of: interval.start, calendar: calendar) - 1
        var days: [Date?] = Array(repeating: nil, count: leading)
        var day = interval.start
        while day < interval.end {
            days.append(day)
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? interval.end
        }
        return days
    }

    private func dayCell(_ day: Date, calendar: Calendar) -> some View {
        let status = session.streakDay(day)
        let future = day > .now
        return VStack(spacing: 2) {
            Text("\(calendar.component(.day, from: day))")
                .font(.subheadline.weight(calendar.isDateInToday(day) ? .heavy : .semibold)).monospacedDigit()
                .foregroundStyle(future ? .tertiary : .primary)
            if status.feeling == .sick {
                Image(systemName: "thermometer.medium").font(.caption2).foregroundStyle(Theme.feelingSick)
            } else if status.counts {
                Image(systemName: "flame.fill").font(.caption2).foregroundStyle(Theme.accent)
            } else {
                Circle().fill(status.trainedAny ? Theme.training : (status.planned && !future ? Theme.border : .clear)).frame(width: 6, height: 6)
                    .frame(height: 12)
            }
        }
        .frame(height: 40)
        .frame(maxWidth: .infinity)
        .background(calendar.isDateInToday(day) ? Theme.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.formatted(.dateTime.day().month(.wide).locale(DateText.locale)))
        .accessibilityValue(status.counts ? "gezählt" : (status.trainedAny ? "trainiert" : "nicht gezählt"))
    }

    private func legend(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text)
        }
    }
}
