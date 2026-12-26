import SwiftUI
import InstanTrainKit

/// The three ways to look at the athlete (the body itself is turned by swiping).
enum MapViewpoint: String, CaseIterable, Identifiable {
    case overview, upper, lower
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: "Gesamt"
        case .upper: "Oben"
        case .lower: "Unten"
        }
    }
}

/// The body map: a grid of nine areas over the athlete, coloured by the strength profile. A tap
/// zooms into an area – the figure slides aside and the area's fine muscles appear next to it;
/// tapping one shows only that muscle (strength, main exercises with 10 reps + 1RM, edit button),
/// the others fade out. A tap beside the body goes back to the whole body. Swiping turns it.
/// Everything comes from the one strength profile, so values update live everywhere.
struct MuscleMapView: View {
    let profile: StrengthProfile
    var height: CGFloat = 430
    var unit: WeightUnit = .kg
    /// Exercise lines for a muscle (own history first); default: estimates from the profile.
    var lines: ((DetailMuscle) -> [MuscleInsight.Line])?
    var weekText: ((DetailMuscle) -> String?)?
    var onEdit: ((MuscleGroup) -> Void)?
    @Binding var selected: DetailMuscle?
    var initialZone: BodyZone?
    /// Mirrors the open area, so chips outside the map can open one (nil = whole body).
    var openZone: Binding<BodyZone?>?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewpoint: MapViewpoint = .overview
    @State private var zone: BodyZone?
    @State private var side: BodyMapSide = .front
    @State private var angle: Double = 0
    @State private var dragStart: Double?
    @State private var didAppear = false

    var body: some View {
        VStack(spacing: 12) {
            viewpointBar
            GeometryReader { proxy in
                let size = proxy.size
                ZStack(alignment: .topLeading) {
                    // A tap beside the athlete goes back to the whole body.
                    Color.clear.contentShape(Rectangle()).onTapGesture(perform: showWholeBody)
                    figure(in: size)
                    if zone == nil { grid(in: size).transition(.opacity) }
                    if let zone {
                        ZonePanel(zone: zone, profile: profile, unit: unit,
                                  lines: lines, weekText: weekText, onEdit: onEdit, selected: $selected,
                                  onBack: back, onSelect: select)
                            .frame(width: size.width * 0.58, height: size.height)
                            .offset(x: size.width * 0.42)
                            .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                    }
                    controls(in: size)
                }
            }
            .frame(height: height)
            .clipped()
        }
        .onAppear {
            guard !didAppear else { return }
            didAppear = true
            if let initialZone {
                show(zone: initialZone, selecting: selected.flatMap { initialZone.muscles.contains($0) ? $0 : nil }, animated: false)
            } else if let selected {
                show(zone: BodyZone.zone(of: selected), selecting: selected, animated: false)
            }
        }
        .onChange(of: selected) { _, muscle in
            // Selected from outside (chips): open its area and turn to it.
            guard let muscle, zone?.muscles.contains(muscle) != true else { return }
            withAnimation(motion) { zone = BodyZone.zone(of: muscle); viewpoint = .overview }
            if !muscle.sides.contains(side) { flip(to: muscle.preferredSide) }
        }
        .onChange(of: zone) { _, open in
            if let openZone, openZone.wrappedValue != open { openZone.wrappedValue = open }
        }
        .onChange(of: openZone?.wrappedValue) { _, requested in
            // Opened from outside (zone chips): the area with all its muscles.
            guard let requested, requested != zone else {
                if requested == nil, zone != nil, openZone != nil { show(zone: nil) }
                return
            }
            show(zone: requested)
        }
        .sensoryFeedback(.selection, trigger: selected)
        .sensoryFeedback(.impact(weight: .light), trigger: zone)
    }

    // MARK: Top bar

    private var viewpointBar: some View {
        HStack(spacing: 6) {
            ForEach(MapViewpoint.allCases) { item in
                Button {
                    withAnimation(motion) {
                        viewpoint = item
                        zone = nil
                        selected = nil
                    }
                } label: {
                    Text(item.title).font(.subheadline.weight(.heavy)).frame(maxWidth: .infinity, minHeight: 38)
                }
                .buttonStyle(.tile(selected: viewpoint == item && zone == nil, corner: 12))
                .accessibilityAddTraits(viewpoint == item ? .isSelected : [])
            }
        }
    }

    // MARK: Figure

    private var motion: Animation { reduceMotion ? .easeInOut(duration: 0.25) : Theme.Motion.focus }

    /// Where the figure sits: whole body, upper/lower half, or a zone fitted into the left part.
    private func placement(in size: CGSize) -> (scale: CGFloat, offset: CGSize) {
        let fit = AthleteGeometry.transform(fitting: CGRect(origin: .zero, size: size))
        let target: CGRect
        let area: CGRect
        if let zone {
            area = AthleteGeometry.zoneBounds(zone)
            target = CGRect(x: 4, y: 8, width: size.width * 0.4, height: size.height - 16)
        } else {
            switch viewpoint {
            case .overview: return (0.86, .zero)
            case .upper: area = CGRect(x: 20, y: 40, width: 160, height: 190)
            case .lower: area = CGRect(x: 40, y: 190, width: 120, height: 230)
            }
            target = CGRect(origin: .zero, size: size).insetBy(dx: 8, dy: 8)
        }
        let viewArea = area.applying(fit)
        let scale = min(target.width / viewArea.width, target.height / viewArea.height, 3.2)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let scaledMid = CGPoint(x: center.x + scale * (viewArea.midX - center.x), y: center.y + scale * (viewArea.midY - center.y))
        return (scale, CGSize(width: target.midX - scaledMid.x, height: target.midY - scaledMid.y))
    }

    private func figure(in size: CGSize) -> some View {
        let place = placement(in: size)
        // Zoomed: the area's muscles; one tapped: only that one, the others fade.
        let focus = zone.map { open in selected.flatMap { open.muscles.contains($0) ? Set([$0]) : nil } ?? Set(open.muscles) }
        return FlipContainer(angle: angle, reduceMotion: reduceMotion) {
            DetailFigure(side: .front, color: color, selected: selected, focus: focus).overlay { tapLayer(.front) }
        } back: {
            DetailFigure(side: .back, color: color, selected: selected, focus: focus).overlay { tapLayer(.back) }
        }
        .frame(width: size.width, height: size.height)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: profile)
        .scaleEffect(place.scale)
        .offset(place.offset)
        .contentShape(Rectangle())
        .gesture(swipe)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Körperkarte, \(side.displayName)")
        .accessibilityRepresentation {
            VStack {
                ForEach(BodyZone.allCases) { item in
                    Button("\(item.displayName), \(item.percent(profile: profile)) Prozent") { show(zone: item) }
                }
                Button("Körper drehen") { flip(to: side.flipped) }
            }
        }
    }

    private func tapLayer(_ layerSide: BodyMapSide) -> some View {
        GeometryReader { proxy in
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { location in
                    let transform = AthleteGeometry.transform(fitting: CGRect(origin: .zero, size: proxy.size))
                    let point = location.applying(transform.inverted())
                    // Beside the body (a little margin around the outline): back to the whole body.
                    guard AthleteGeometry.isOnBody(point, tolerance: 6 / max(transform.a, 0.1)) else {
                        showWholeBody()
                        return
                    }
                    if let zone {
                        let tolerance = 14 / max(transform.a, 0.1)
                        if let muscle = AthleteGeometry.muscle(at: point, side: layerSide, tolerance: tolerance) {
                            if zone.muscles.contains(muscle) { select(muscle) } else { show(zone: BodyZone.zone(of: muscle), selecting: muscle) }
                        }
                    } else if let tapped = AthleteGeometry.zone(at: point, side: layerSide) {
                        show(zone: tapped)
                    } else if let muscle = AthleteGeometry.muscle(at: point, side: layerSide, tolerance: 18 / max(transform.a, 0.1)) {
                        show(zone: BodyZone.zone(of: muscle), selecting: muscle)
                    }
                }
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height), !reduceMotion else { return }
                if dragStart == nil { dragStart = angle }
                angle = (dragStart ?? 0) + Double(value.translation.width) * 0.6
            }
            .onEnded { value in
                defer { dragStart = nil }
                guard abs(value.translation.width) > abs(value.translation.height),
                      abs(value.translation.width) > 40 || abs(value.predictedEndTranslation.width) > 120 else {
                    withAnimation(reduceMotion ? nil : Theme.Motion.flip) { angle = restingAngle(for: side) }
                    return
                }
                flip(to: side.flipped, forward: value.translation.width >= 0)
            }
    }

    // MARK: Grid (overview)

    /// Overview grid: dashed areas on the figure, labels in two columns beside it with a leader line.
    private func grid(in size: CGSize) -> some View {
        let place = placement(in: size)
        let fit = AthleteGeometry.transform(fitting: CGRect(origin: .zero, size: size))
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        func toView(_ rect: CGRect) -> CGRect {
            let r = rect.applying(fit)
            return CGRect(x: center.x + place.scale * (r.minX - center.x) + place.offset.width,
                          y: center.y + place.scale * (r.minY - center.y) + place.offset.height,
                          width: r.width * place.scale, height: r.height * place.scale)
        }
        let zones = BodyZone.zones(on: side).filter { item in
            switch viewpoint {
            case .overview: true
            case .upper: item.isUpperBody
            case .lower: !item.isUpperBody
            }
        }
        let labelWidth: CGFloat = 78
        let labelHeight: CGFloat = 34
        // Left column: areas on the viewer's left half; right column: the rest.
        let spots = zones.map { item -> (zone: BodyZone, rects: [CGRect], left: Bool) in
            let rects = AthleteGeometry.zoneRects(item).map(toView)
            let anchor = rects.min { $0.midX < $1.midX } ?? .zero
            return (item, rects, rects.count > 1 || anchor.midX < size.width * 0.46)
        }
        func column(_ left: Bool) -> [(zone: BodyZone, target: CGPoint, y: CGFloat)] {
            var placed: [(zone: BodyZone, target: CGPoint, y: CGFloat)] = []
            for spot in spots.filter({ $0.left == left }).sorted(by: { ($0.rects.first?.midY ?? 0) < ($1.rects.first?.midY ?? 0) }) {
                let rect = left ? (spot.rects.min { $0.midX < $1.midX } ?? .zero) : (spot.rects.max { $0.midX < $1.midX } ?? .zero)
                let target = CGPoint(x: left ? rect.minX + 3 : rect.maxX - 3, y: rect.midY)
                var y = max(2, min(size.height - labelHeight - 40, rect.midY - labelHeight / 2))
                if let last = placed.last { y = max(y, last.y + labelHeight + 6) }
                placed.append((spot.zone, target, y))
            }
            return placed
        }
        let labels = column(true).map { ($0, true) } + column(false).map { ($0, false) }
        return ZStack(alignment: .topLeading) {
            ForEach(spots, id: \.zone) { spot in
                ForEach(Array(spot.rects.enumerated()), id: \.offset) { _, rect in
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                        .allowsHitTesting(false)
                }
            }
            Path { path in
                for (item, left) in labels {
                    let x = left ? 4 + labelWidth : size.width - 4 - labelWidth
                    path.move(to: CGPoint(x: x, y: item.y + labelHeight / 2))
                    path.addLine(to: item.target)
                }
            }
            .stroke(Theme.bodyOutline.opacity(0.8), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            .allowsHitTesting(false)
            ForEach(labels, id: \.0.zone) { item, left in
                ZoneLabel(title: item.zone.displayName, percent: zoneValue(item.zone))
                    .frame(width: labelWidth, height: labelHeight)
                    .offset(x: left ? 4 : size.width - 4 - labelWidth, y: item.y)
                    .onTapGesture { show(zone: item.zone) }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func zoneValue(_ zone: BodyZone) -> String { "\(zone.percent(profile: profile)) %" }

    // MARK: Controls

    private func controls(in size: CGSize) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Spacer()
            }
            Spacer()
            HStack {
                Button { flip(to: side.flipped) } label: {
                    Label(side == .front ? "Rücken" : "Vorne", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.heavy)).padding(.horizontal, 4).frame(minHeight: 32)
                }
                .buttonStyle(.chunky(.neutral))
                .accessibilityLabel(side == .front ? "Zum Rücken drehen" : "Nach vorne drehen")
                Spacer()
            }
            .opacity(zone == nil ? 1 : 0.95)
            .frame(maxWidth: zone == nil ? .infinity : size.width * 0.42, alignment: .leading)
        }
        .padding(2)
    }

    // MARK: Colours

    /// Strength profile: weak muscles light, strong ones deep orange.
    private func color(_ muscle: DetailMuscle) -> Color {
        let intensity = min(1, max(0.15, (muscle.index(profile: profile) - 0.3) / 1.3))
        return Theme.accent.opacity(0.22 + 0.78 * intensity)
    }

    // MARK: Actions

    private func show(zone next: BodyZone?, selecting muscle: DetailMuscle? = nil, animated: Bool = true) {
        let change = {
            zone = next
            selected = muscle
            if let next {
                viewpoint = .overview
                let wanted = muscle?.preferredSide ?? next.side
                if wanted != side { flip(to: wanted) }
            }
        }
        if animated { withAnimation(motion, change) } else { change() }
    }

    /// The whole body again: no area, no muscle, "Gesamt".
    private func showWholeBody() {
        guard zone != nil || selected != nil || viewpoint != .overview else { return }
        withAnimation(motion) {
            zone = nil
            selected = nil
            viewpoint = .overview
        }
    }

    /// One level up: a single muscle → all muscles of its area → the whole body.
    private func back() {
        if let selected, zone?.muscles.contains(selected) == true {
            withAnimation(motion) { self.selected = nil }
        } else {
            show(zone: nil)
        }
    }

    private func select(_ muscle: DetailMuscle) {
        withAnimation(motion) {
            if zone == nil || !(zone?.muscles.contains(muscle) ?? false) { zone = BodyZone.zone(of: muscle) }
            selected = selected == muscle ? nil : muscle
        }
        if !muscle.sides.contains(side) { flip(to: muscle.preferredSide) }
    }

    private func restingAngle(for side: BodyMapSide) -> Double {
        let turns = (angle / 180).rounded()
        let showsBack = Int(turns).isMultiple(of: 2) == false
        return turns * 180 + ((showsBack == (side == .back)) ? 0 : 180)
    }

    private func flip(to target: BodyMapSide, forward: Bool = true) {
        side = target
        let base = (angle / 180).rounded() * 180
        let showsBack = Int(base / 180).isMultiple(of: 2) == false
        let goal = showsBack != (target == .back) ? base + (forward ? 180 : -180) : base
        withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : Theme.Motion.flip) { angle = goal }
    }
}

/// Small label of a grid area: name + value.
private struct ZoneLabel: View {
    let title: String
    let percent: String

    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(.caption2.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.7)
            Text(percent).font(.caption2.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.accent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border, lineWidth: 1.5))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Next to the zoomed figure: the area's fine muscles, one expanded with its exercises.
private struct ZonePanel: View {
    let zone: BodyZone
    let profile: StrengthProfile
    let unit: WeightUnit
    let lines: ((DetailMuscle) -> [MuscleInsight.Line])?
    let weekText: ((DetailMuscle) -> String?)?
    let onEdit: ((MuscleGroup) -> Void)?
    @Binding var selected: DetailMuscle?
    let onBack: () -> Void
    let onSelect: (DetailMuscle) -> Void

    /// Only the tapped muscle; nothing tapped yet: all muscles of the area to choose from.
    private var visible: [DetailMuscle] {
        selected.flatMap { zone.muscles.contains($0) ? [$0] : nil } ?? zone.muscles
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left").font(.caption.weight(.heavy)).frame(width: 30, height: 30)
                    }
                    .buttonStyle(.tile(corner: 10))
                    .accessibilityLabel(visible.count == 1 && zone.muscles.count > 1 ? "Alle Muskeln von \(zone.displayName)" : "Zurück zur Gesamtübersicht")
                    VStack(alignment: .leading, spacing: 0) {
                        Text(zone.displayName).font(.headline.weight(.heavy))
                        Text("\(zone.percent(profile: profile)) % der Grenze").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                ForEach(visible) { muscle in
                    MuscleRow(muscle: muscle, profile: profile, isSelected: selected == muscle,
                              lines: selected == muscle ? (lines?(muscle) ?? MuscleInsight.lines(for: muscle, profile: profile, unit: unit)) : [],
                              weekText: selected == muscle ? weekText?(muscle) : nil,
                              onEdit: muscle.group.flatMap { group in onEdit.map { edit in { edit(group) } } }) {
                        onSelect(muscle)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
            }
            .padding(.leading, 6)
            .padding(.vertical, 4)
        }
    }
}

private struct MuscleRow: View {
    let muscle: DetailMuscle
    let profile: StrengthProfile
    let isSelected: Bool
    let lines: [MuscleInsight.Line]
    let weekText: String?
    let onEdit: (() -> Void)?
    let onTap: () -> Void

    var body: some View {
        let percent = muscle.percent(profile: profile)
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(muscle.displayName).font(.subheadline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 4)
                        Text("\(percent) %").font(.subheadline.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.accent)
                            .contentTransition(.numericText(value: Double(percent)))
                    }
                    ChunkyProgressBar(value: Double(percent) / 100, height: 8)
                    HStack(spacing: 4) {
                        Text(StrengthTier(level: muscle.level(profile: profile)).label)
                        Text("·")
                        Text(muscle.source(profile: profile).displayName)
                        if muscle.sides.count == 1, muscle.preferredSide == .back { Image(systemName: "arrow.uturn.backward").accessibilityLabel("hinten") }
                    }
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isSelected {
                VStack(alignment: .leading, spacing: 6) {
                    if let weekText { Text(weekText).font(.caption2.weight(.semibold)).foregroundStyle(.secondary) }
                    ForEach(lines, id: \.self) { line in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(line.title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                            Text(line.value).font(.caption.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.accent)
                                .lineLimit(1).minimumScaleFactor(0.75)
                            if let oneRepMax = line.oneRepMax {
                                Text(oneRepMax).font(.caption2.weight(.bold)).monospacedDigit().foregroundStyle(.secondary)
                                    .lineLimit(1).minimumScaleFactor(0.75)
                            }
                            Text(line.source).font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if let onEdit {
                        Button(action: onEdit) { Label("Werte eintragen", systemImage: "pencil") }
                            .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(10)
        .cardSurface(corner: 14, highlighted: isSelected)
        .accessibilityElement(children: .contain)
    }
}

extension MuscleInsight {
    /// Main exercises of a fine muscle with 10 reps + 1RM – from the profile only (onboarding).
    static func lines(for muscle: DetailMuscle, profile: StrengthProfile, unit: WeightUnit,
                      library: [ExerciseDefinition] = ExerciseLibrary.exercises) -> [Line] {
        let display = WeightDisplay(unit: unit)
        return muscle.mainExercises(library: library).map { exercise in
            ExerciseStrength(exercise: exercise, profile: profile, best: nil).line(exercise: exercise, display: display)
                ?? repsLine(exercise, profile: profile)
        }
    }

    /// Signed in: own best sets as they are (+ 1RM), the rest derived from the profile.
    @MainActor
    static func lines(for muscle: DetailMuscle, workout: WorkoutService, display: WeightDisplay) -> [Line] {
        muscle.mainExercises(library: workout.catalog.all, usage: workout.usage).map { exercise in
            ExerciseStrength(exercise: exercise, profile: workout.strengthProfile, best: workout.bestRecentSet(for: exercise.id))
                .line(exercise: exercise, display: display) ?? repsLine(exercise, profile: workout.strengthProfile)
        }
    }

    static func repsLine(_ exercise: ExerciseDefinition, profile: StrengthProfile) -> Line {
        let source = (profile.strength(for: exercise)?.source ?? .estimated).displayName
        if let reps = profile.targetReps(for: exercise) {
            return Line(title: exercise.title, value: exercise.unitType == .duration ? "≈ \(reps) s" : "≈ \(reps) Wdh.", source: source)
        }
        return Line(title: exercise.title, value: "\(exercise.repRange.lowerBound)–\(exercise.repRange.upperBound) Wdh.", source: "geschätzt")
    }
}
