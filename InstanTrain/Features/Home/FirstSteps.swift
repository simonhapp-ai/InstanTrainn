import SwiftUI
import InstanTrainKit

/// The first things to try. Until done, each one carries a red "!" wherever it can be started
/// (LOS, a muscle, an article, the profile) and in the Heute checklist.
enum FirstStep: String, CaseIterable, Identifiable {
    case workout, bodyMap, article, photo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .workout: "Starte dein erstes Training"
        case .bodyMap: "Tippe auf einen Muskel"
        case .article: "Lies einen Beitrag"
        case .photo: "Füg ein Profilfoto hinzu"
        }
    }

    var detail: String {
        switch self {
        case .workout: "Ein Tipp auf LOS – alles ist vorbereitet."
        case .bodyMap: "Sieh, wie stark du bist und womit du startest."
        case .article: "Kurz erklärt: wie Muskeln wachsen und mehr."
        case .photo: "Damit es dein Profil wird."
        }
    }

    var symbol: String {
        switch self {
        case .workout: "bolt.fill"
        case .bodyMap: "figure.arms.open"
        case .article: "book.fill"
        case .photo: "person.crop.circle.fill"
        }
    }
}

extension SessionServices {
    private func firstStepKey(_ step: FirstStep) -> String { "firstSteps.\(user.id.uuidString).\(step.rawValue)" }

    /// Done from real data where possible (a workout, a photo), else a flag.
    func isDone(_ step: FirstStep, photos: ProfilePhotoStore) -> Bool {
        let _ = store.revision
        let _ = firstStepsRevision
        switch step {
        case .workout: return workout.isActive || !workoutRepository.completedWorkouts().isEmpty
        case .photo: return photos.hasPhoto(for: user.id)
        case .bodyMap, .article: return defaults.bool(forKey: firstStepKey(step))
        }
    }

    func markFirstStep(_ step: FirstStep) {
        guard !defaults.bool(forKey: firstStepKey(step)) else { return }
        defaults.set(true, forKey: firstStepKey(step))
        firstStepsRevision += 1
    }

    func openFirstSteps(photos: ProfilePhotoStore) -> [FirstStep] {
        FirstStep.allCases.filter { !isDone($0, photos: photos) }
    }
}

/// Small red "!" in the top-right corner of an action that was never used.
struct FirstStepBadge: ViewModifier {
    let isOpen: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if isOpen {
                    Text("!")
                        .font(.caption.weight(.black))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Theme.negative, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.cardBackground, lineWidth: 2))
                        .offset(x: 7, y: -7)
                        .transition(.scale.combined(with: .opacity))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .animation(reduceMotion ? nil : Theme.Motion.standard, value: isOpen)
    }
}

extension View {
    func firstStepBadge(_ isOpen: Bool) -> some View { modifier(FirstStepBadge(isOpen: isOpen)) }
}

/// Home checklist while something is still open: progress and one row per step.
struct FirstStepsCard: View {
    let open: [FirstStep]
    let onSelect: (FirstStep) -> Void

    var body: some View {
        let total = FirstStep.allCases.count
        let done = total - open.count
        Card {
            HStack {
                SectionLabel("Deine ersten Schritte")
                Spacer()
                Text("\(done) von \(total)").font(.caption.weight(.heavy)).monospacedDigit().foregroundStyle(.secondary)
            }
            ChunkyProgressBar(value: Double(done) / Double(total), color: Theme.positive, height: 10)
            ForEach(FirstStep.allCases) { step in
                let isOpen = open.contains(step)
                Button { onSelect(step) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: step.symbol).font(.subheadline.weight(.bold))
                            .foregroundStyle(isOpen ? Theme.accent : Theme.positive)
                            .frame(width: 34, height: 34)
                            .background((isOpen ? Theme.accentSoft : Theme.positive.opacity(0.15)),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(step.title).font(.subheadline.weight(.bold))
                                .strikethrough(!isOpen, color: .secondary)
                                .foregroundStyle(isOpen ? Color.primary : Color.secondary)
                            if isOpen { Text(step.detail).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer(minLength: 0)
                        if isOpen {
                            Text("!").font(.subheadline.weight(.black)).foregroundStyle(.white)
                                .frame(width: 24, height: 24).background(Theme.negative, in: Circle())
                        } else {
                            Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Theme.positive)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isOpen)
                .accessibilityLabel(step.title)
                .accessibilityValue(isOpen ? "noch offen" : "erledigt")
            }
        }
    }
}
