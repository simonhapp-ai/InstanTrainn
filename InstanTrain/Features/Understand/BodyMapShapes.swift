import SwiftUI
import InstanTrainKit

/// Vector geometry of the 2D athlete, in a 200 × 440 design space (x = 100 is the centre line).
/// Every outline is a closed Catmull-Rom curve through a few anchor points, so the figure stays
/// soft and organic; one half is drawn and mirrored. Pure data – no view state.
nonisolated enum AthleteGeometry {
    static let size = CGSize(width: 200, height: 440)

    // MARK: Curve helpers

    /// Smooth closed curve through the points (Catmull-Rom → cubic Bézier).
    static func smooth(_ points: [CGPoint], tension: CGFloat = 0.5) -> Path {
        var path = Path()
        guard points.count > 2 else { return path }
        let n = points.count
        path.move(to: points[0])
        for i in 0..<n {
            let p0 = points[(i - 1 + n) % n], p1 = points[i], p2 = points[(i + 1) % n], p3 = points[(i + 2) % n]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) * tension / 3, y: p1.y + (p2.y - p0.y) * tension / 3)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) * tension / 3, y: p2.y - (p3.y - p1.y) * tension / 3)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        path.closeSubpath()
        return path
    }

    static func mirrored(_ points: [CGPoint]) -> [CGPoint] { points.map { CGPoint(x: size.width - $0.x, y: $0.y) } }

    /// The shape on the viewer's left plus its mirror image.
    static func pair(_ points: [CGPoint]) -> Path {
        var path = smooth(points)
        path.addPath(smooth(mirrored(points)))
        return path
    }

    static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    // MARK: Silhouette

    static let head = Path(ellipseIn: CGRect(x: 84, y: 10, width: 32, height: 41))
    static let neck: [CGPoint] = [p(91, 44), p(90, 66), p(100, 70), p(110, 66), p(109, 44), p(100, 48)]
    static let torso: [CGPoint] = [
        p(100, 60), p(89, 62), p(76, 67), p(65, 74), p(62, 88), p(65, 104), p(67, 128), p(71, 156), p(70, 178),
        p(67, 198), p(73, 214), p(88, 223), p(100, 226), p(112, 223), p(127, 214), p(133, 198), p(130, 178),
        p(129, 156), p(133, 128), p(135, 104), p(138, 88), p(135, 74), p(124, 67), p(111, 62),
    ]
    static let shoulder: [CGPoint] = [p(66, 71), p(55, 73), p(47, 83), p(45, 97), p(50, 108), p(59, 104), p(66, 93), p(69, 80)]
    static let upperArm: [CGPoint] = [p(58, 98), p(47, 100), p(41, 117), p(40, 136), p(42, 151), p(51, 154), p(56, 140), p(59, 118)]
    static let forearm: [CGPoint] = [p(51, 149), p(41, 151), p(35, 166), p(31, 184), p(31, 198), p(39, 200), p(44, 185), p(49, 168), p(53, 157)]
    static let hand: [CGPoint] = [p(39, 197), p(30, 199), p(26, 211), p(27, 225), p(33, 232), p(39, 224), p(41, 210)]
    static let thigh: [CGPoint] = [p(72, 204), p(66, 230), p(66, 258), p(70, 282), p(76, 303), p(90, 305), p(96, 281), p(98, 250), p(99, 226), p(90, 218)]
    static let lowerLeg: [CGPoint] = [p(76, 298), p(72, 318), p(72, 342), p(76, 372), p(80, 399), p(90, 401), p(93, 372), p(94, 341), p(93, 315), p(90, 298)]
    static let foot: [CGPoint] = [p(80, 396), p(76, 410), p(74, 422), p(84, 429), p(95, 427), p(95, 410), p(90, 397)]

    /// All body parts (both halves). Filled together they form one soft silhouette.
    static let silhouetteParts: [Path] = {
        var parts = [head, smooth(neck), smooth(torso)]
        for part in [shoulder, upperArm, forearm, hand, thigh, lowerLeg, foot] { parts.append(pair(part)) }
        return parts
    }()

    // MARK: Muscle regions

    static func region(_ region: BodyMapRegion) -> Path { regions[region] ?? Path() }

    static let regions: [BodyMapRegion: Path] = {
        var r: [BodyMapRegion: Path] = [:]
        // Front
        r[.chest] = pair([p(99, 80), p(88, 77), p(76, 80), p(68, 87), p(66, 97), p(70, 108), p(80, 116), p(92, 118), p(99, 113)])
        r[.frontDelts] = pair([p(66, 75), p(56, 77), p(49, 87), p(47, 99), p(53, 104), p(61, 98), p(67, 88)])
        r[.biceps] = pair([p(56, 107), p(48, 109), p(44, 121), p(44, 136), p(48, 146), p(53, 140), p(56, 124)])
        r[.forearmsFront] = pair([p(49, 156), p(42, 158), p(37, 171), p(34, 186), p(37, 194), p(42, 186), p(47, 171)])
        var abs = Path()
        for (top, bottom, inset) in [(CGFloat(122), CGFloat(140), CGFloat(0)), (143, 161, 0.5), (164, 182, 1), (185, 206, 2.5)] {
            for left in [true, false] {
                let rect = left ? CGRect(x: 89 + inset, y: top, width: 9.5 - inset, height: bottom - top)
                                : CGRect(x: 101.5, y: top, width: 9.5 - inset, height: bottom - top)
                abs.addRoundedRect(in: rect, cornerSize: CGSize(width: 3.5, height: 3.5), style: .continuous)
            }
        }
        r[.abs] = abs
        r[.obliques] = pair([p(86, 122), p(78, 125), p(73, 141), p(73, 161), p(77, 179), p(84, 187), p(87, 170), p(87.5, 147)])
        var quads = pair([p(88, 226), p(78, 222), p(72, 236), p(70, 260), p(73, 283), p(80, 296), p(88, 291), p(92, 270), p(94, 246)])
        quads.addPath(pair([p(92, 268), p(88, 281), p(90, 295), p(96, 293), p(98, 280)]))
        r[.quads] = quads
        r[.adductors] = pair([p(98, 229), p(94.5, 237), p(94, 254), p(96.5, 262), p(99, 250)])
        r[.shins] = pair([p(80, 312), p(76, 326), p(77, 350), p(82, 371), p(86, 369), p(87, 344), p(86, 322)])
        // Back
        r[.traps] = smooth([p(100, 56), p(90, 62), p(77, 69), p(67, 77), p(80, 88), p(90, 103), p(100, 127), p(110, 103),
                            p(120, 88), p(133, 77), p(123, 69), p(110, 62)])
        r[.rearDelts] = r[.frontDelts]
        r[.lats] = pair([p(69, 98), p(65, 110), p(67, 129), p(72, 149), p(79, 164), p(86, 171), p(89, 157), p(88, 135), p(84, 115), p(77, 103)])
        r[.triceps] = pair([p(56, 104), p(48, 106), p(43, 120), p(43, 138), p(47, 148), p(53, 142), p(57, 124)])
        r[.forearmsBack] = r[.forearmsFront]
        r[.lowerBack] = pair([p(98.5, 146), p(93.5, 149), p(91.5, 168), p(92.5, 189), p(98.5, 194)])
        r[.glutes] = pair([p(98, 199), p(86, 197), p(74, 203), p(70, 217), p(74, 232), p(86, 239), p(98, 235), p(99, 216)])
        r[.hamstrings] = pair([p(96, 243), p(84, 241), p(74, 247), p(70, 265), p(74, 285), p(80, 297), p(90, 293), p(96, 273), p(98, 255)])
        var calves = pair([p(80, 307), p(74, 319), p(74, 341), p(80, 359), p(86, 351), p(86, 323)])
        calves.addPath(pair([p(88, 307), p(86, 323), p(87, 349), p(92, 363), p(96, 345), p(95, 319)]))
        r[.calves] = calves
        return r
    }()

    /// Fine anatomical lines inside regions (sternum, linea alba, hamstring split, spine).
    static func detailLines(_ side: BodyMapSide) -> Path {
        var path = Path()
        func line(_ a: CGPoint, _ b: CGPoint) { path.move(to: a); path.addLine(to: b) }
        switch side {
        case .front:
            line(p(100, 80), p(100, 116))
        case .back:
            line(p(100, 140), p(100, 200))
            line(p(85, 246), p(86, 292)); line(p(115, 246), p(114, 292))
        }
        return path
    }

    /// Centre of a region in design space (for generous hit-testing and focus).
    static func center(_ region: BodyMapRegion) -> CGPoint {
        let box = self.region(region).boundingRect
        return CGPoint(x: box.midX, y: box.midY)
    }

    /// The tappable region at a design-space point: exact hit first, otherwise the nearest
    /// region centre within `tolerance` (small muscles get a ≥ 44 pt effective target).
    static func hit(_ point: CGPoint, side: BodyMapSide, tolerance: CGFloat) -> BodyMapRegion? {
        let candidates = BodyMapRegion.regions(on: side).filter { $0.muscleGroup != nil }
        if let exact = candidates.first(where: { region($0).contains(point) }) { return exact }
        // Nearest outline point of each half (regions are mirrored pairs).
        let scored = candidates.map { candidate -> (BodyMapRegion, CGFloat) in
            let box = region(candidate).boundingRect.insetBy(dx: -tolerance, dy: -tolerance)
            guard box.contains(point) else { return (candidate, .infinity) }
            let c = center(candidate)
            let dx = min(abs(point.x - c.x), abs(point.x - (size.width - c.x)))
            return (candidate, hypot(dx, point.y - c.y))
        }
        return scored.filter { $0.1.isFinite }.min { $0.1 < $1.1 }?.0
    }
}

/// Draws a design-space path scaled to fit the view (aspect preserved, centred).
struct DesignShape: Shape {
    let path: Path

    nonisolated func path(in rect: CGRect) -> Path {
        path.applying(AthleteGeometry.transform(fitting: rect))
    }
}

extension AthleteGeometry {
    nonisolated static func transform(fitting rect: CGRect) -> CGAffineTransform {
        let scale = min(rect.width / size.width, rect.height / size.height)
        let dx = rect.minX + (rect.width - size.width * scale) / 2
        let dy = rect.minY + (rect.height - size.height * scale) / 2
        return CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale)
    }
}

// MARK: - Fine muscles and the overview grid

extension AthleteGeometry {
    private static func band(_ y0: CGFloat, _ y1: CGFloat) -> Path { Path(CGRect(x: 0, y: y0, width: size.width, height: y1 - y0)) }
    /// The half of each delt next to the neck (front delt in front, rear delt behind).
    private static let medialDelts = Path(CGRect(x: 56, y: 0, width: 88, height: size.height))

    /// The fine muscles per side, cut out of the drawn regions (chest in three bands, delts in
    /// front/side/rear heads, the trapezius into upper traps and mid back).
    static let detailPaths: [BodyMapSide: [DetailMuscle: Path]] = {
        let chest = region(.chest)
        let delts = region(.frontDelts)
        let traps = region(.traps)
        var front: [DetailMuscle: Path] = [
            .upperChest: chest.intersection(band(0, 91)),
            .midChest: chest.intersection(band(91, 104)),
            .lowerChest: chest.intersection(band(104, 140)),
            .frontDelts: delts.intersection(medialDelts),
            .sideDelts: delts.subtracting(medialDelts),
            .biceps: region(.biceps),
            .forearms: region(.forearmsFront),
            .abs: region(.abs),
            .obliques: region(.obliques),
            .quads: region(.quads),
            .adductors: region(.adductors),
            .shins: region(.shins),
        ]
        front[.sideDelts] = delts.subtracting(medialDelts)
        let back: [DetailMuscle: Path] = [
            .upperTraps: traps.intersection(band(0, 87)),
            .midBack: traps.intersection(band(87, 140)),
            .rearDelts: delts.intersection(medialDelts),
            .sideDelts: delts.subtracting(medialDelts),
            .lats: region(.lats),
            .lowerBack: region(.lowerBack),
            .triceps: region(.triceps),
            .forearms: region(.forearmsBack),
            .glutes: region(.glutes),
            .hamstrings: region(.hamstrings),
            .calves: region(.calves),
        ]
        return [.front: front, .back: back]
    }()

    static func path(_ muscle: DetailMuscle, side: BodyMapSide) -> Path { detailPaths[side]?[muscle] ?? Path() }

    /// The grid areas in design space (arms are one area on both sides of the body).
    static func zoneRects(_ zone: BodyZone) -> [CGRect] {
        func mirrored(_ rect: CGRect) -> [CGRect] {
            [rect, CGRect(x: size.width - rect.maxX, y: rect.minY, width: rect.width, height: rect.height)]
        }
        switch zone {
        case .shoulders: return mirrored(CGRect(x: 40, y: 66, width: 28, height: 42))
        case .chest: return [CGRect(x: 68, y: 72, width: 64, height: 50)]
        case .arms: return mirrored(CGRect(x: 26, y: 108, width: 34, height: 94))
        case .core: return [CGRect(x: 70, y: 122, width: 60, height: 90)]
        case .thighs: return [CGRect(x: 64, y: 216, width: 72, height: 88)]
        case .upperBack: return [CGRect(x: 62, y: 54, width: 76, height: 86)]
        case .lowerBack: return [CGRect(x: 80, y: 140, width: 40, height: 56)]
        case .glutes: return [CGRect(x: 66, y: 196, width: 68, height: 46)]
        case .calves: return [CGRect(x: 68, y: 300, width: 64, height: 72)]
        }
    }

    /// Everything a zone shows when zoomed (its grid area plus its muscles on both sides).
    static func zoneBounds(_ zone: BodyZone) -> CGRect {
        var rect = zoneRects(zone).reduce(CGRect.null) { $0.union($1) }
        for muscle in zone.muscles {
            for side in muscle.sides { rect = rect.union(path(muscle, side: side).boundingRect) }
        }
        return rect.insetBy(dx: -6, dy: -6)
    }

    /// Whether a point lies on the athlete (any body part, `tolerance` around the outline).
    static func isOnBody(_ point: CGPoint, tolerance: CGFloat = 0) -> Bool {
        silhouetteParts.contains { part in
            part.contains(point) || (tolerance > 0 && part.boundingRect.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
                && [CGPoint(x: tolerance, y: 0), CGPoint(x: -tolerance, y: 0), CGPoint(x: 0, y: tolerance), CGPoint(x: 0, y: -tolerance)]
                    .contains { part.contains(CGPoint(x: point.x + $0.x, y: point.y + $0.y)) })
        }
    }

    static func zone(at point: CGPoint, side: BodyMapSide) -> BodyZone? {
        BodyZone.zones(on: side).first { zone in zoneRects(zone).contains { $0.contains(point) } }
    }

    /// The fine muscle at a point: exact hit first, then the nearest within `tolerance`.
    static func muscle(at point: CGPoint, side: BodyMapSide, tolerance: CGFloat, among candidates: [DetailMuscle]? = nil) -> DetailMuscle? {
        let muscles = (candidates ?? DetailMuscle.muscles(on: side)).filter { $0.sides.contains(side) }
        if let exact = muscles.first(where: { path($0, side: side).contains(point) }) { return exact }
        return muscles.map { muscle -> (DetailMuscle, CGFloat) in
            let box = path(muscle, side: side).boundingRect
            guard box.insetBy(dx: -tolerance, dy: -tolerance).contains(point) else { return (muscle, .infinity) }
            let dx = max(box.minX - point.x, 0, point.x - box.maxX)
            let dy = max(box.minY - point.y, 0, point.y - box.maxY)
            return (muscle, hypot(dx, dy))
        }
        .filter { $0.1.isFinite }
        .min { $0.1 < $1.1 }?.0
    }

    /// Anatomical separation lines that make the figure read as an athlete.
    static func muscleLines(_ side: BodyMapSide) -> Path {
        var path = detailLines(side)
        func line(_ a: CGPoint, _ b: CGPoint) { path.move(to: a); path.addLine(to: b) }
        func mirroredLine(_ a: CGPoint, _ b: CGPoint) {
            line(a, b)
            line(CGPoint(x: size.width - a.x, y: a.y), CGPoint(x: size.width - b.x, y: b.y))
        }
        switch side {
        case .front:
            mirroredLine(p(68, 91), p(98, 91))   // upper | mid chest
            mirroredLine(p(70, 104), p(98, 104)) // mid | lower chest
            mirroredLine(p(56, 79), p(56, 101))  // front | side delt
        case .back:
            mirroredLine(p(72, 87), p(96, 87))   // upper traps | mid back
            mirroredLine(p(56, 79), p(56, 101))  // rear | side delt
        }
        return path
    }
}

/// One side of the athlete with its fine muscles.
struct DetailFigure: View {
    let side: BodyMapSide
    let color: (DetailMuscle) -> Color
    let selected: DetailMuscle?
    /// Muscles outside the zone in focus are dimmed.
    var focus: Set<DetailMuscle>?
    /// `.comic`: the exercise graphic – bold ink outlines around the body and every muscle (same colours).
    var style: Style = .map

    enum Style { case map, comic }

    private var outlineWidth: CGFloat { style == .comic ? 4 : 3 }
    private var muscleStroke: CGFloat { style == .comic ? 1.5 : 0.8 }
    private var ink: Color { style == .comic ? Theme.bodyInk : Theme.bodyOutline }

    var body: some View {
        ZStack {
            ForEach(Array(AthleteGeometry.silhouetteParts.enumerated()), id: \.offset) { _, part in
                DesignShape(path: part).stroke(ink, style: StrokeStyle(lineWidth: outlineWidth, lineJoin: .round))
            }
            ForEach(Array(AthleteGeometry.silhouetteParts.enumerated()), id: \.offset) { _, part in
                DesignShape(path: part).fill(Theme.bodyBase)
            }
            ForEach(DetailMuscle.muscles(on: side)) { muscle in
                let isSelected = muscle == selected
                let isDimmed = focus.map { !$0.contains(muscle) } ?? false
                DesignShape(path: AthleteGeometry.path(muscle, side: side))
                    .fill(isSelected ? Theme.accent : color(muscle))
                    .opacity(isDimmed ? 0.35 : 1)
                    .overlay(DesignShape(path: AthleteGeometry.path(muscle, side: side))
                        .stroke(isSelected ? Theme.accentEdge : ink.opacity(style == .comic ? 0.85 : 0.55),
                                style: StrokeStyle(lineWidth: isSelected ? 2.2 : muscleStroke, lineJoin: .round)))
            }
            DesignShape(path: AthleteGeometry.muscleLines(side))
                .stroke(ink.opacity(0.7), style: StrokeStyle(lineWidth: style == .comic ? 1.3 : 0.9, lineCap: .round))
        }
    }
}
