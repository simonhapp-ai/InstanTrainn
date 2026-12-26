import SwiftUI
import InstanTrainKit

/// InstanTrain design system – playful-solid, like a game controller, never noisy:
/// one brand orange from the logo, flat colours (no gradients, no glow), 2 pt outlines and
/// "3D" controls with a darker bottom edge that press down on tap. SF Rounded everywhere.
enum Theme {
    /// Brand orange (asset: #FF6A00 light / #FF8A1F dark) and its darker edge.
    static let accent = Color.accentColor
    static let accentEdge = dynamic(light: (0.78, 0.31, 0.0), dark: (0.78, 0.33, 0.0))
    /// Light orange fill for selected states and highlights.
    static let accentSoft = dynamic(light: (1.0, 0.93, 0.86), dark: (0.30, 0.17, 0.06))

    static let positive = dynamic(light: (0.35, 0.78, 0.0), dark: (0.40, 0.82, 0.12))
    static let positiveEdge = dynamic(light: (0.27, 0.62, 0.0), dark: (0.29, 0.62, 0.05))
    static let gold = dynamic(light: (1.0, 0.78, 0.0), dark: (1.0, 0.80, 0.1))
    static let goldEdge = dynamic(light: (0.88, 0.62, 0.0), dark: (0.84, 0.62, 0.0))
    static let negative = dynamic(light: (1.0, 0.29, 0.29), dark: (1.0, 0.38, 0.38))
    static let negativeEdge = dynamic(light: (0.82, 0.19, 0.19), dark: (0.78, 0.22, 0.22))
    /// Training (calendar, rings, sleep bar).
    static let training = dynamic(light: (0.11, 0.69, 0.96), dark: (0.25, 0.75, 1.0))
    /// The five levels of the daily check-in: krank … kraftvoll.
    static let feelingSick = dynamic(light: (0.66, 0.07, 0.10), dark: (0.80, 0.18, 0.20))
    static let feelingDrained = dynamic(light: (0.95, 0.33, 0.13), dark: (1.0, 0.42, 0.22))
    static let feelingTired = dynamic(light: (0.96, 0.75, 0.0), dark: (1.0, 0.80, 0.12))
    static let feelingNormal = dynamic(light: (0.35, 0.78, 0.0), dark: (0.40, 0.82, 0.12))
    static let feelingStrong = dynamic(light: (0.05, 0.52, 0.22), dark: (0.15, 0.66, 0.32))
    /// Sleep (night blue) in "Dein Tag".
    static let night = dynamic(light: (0.36, 0.38, 0.92), dark: (0.52, 0.55, 1.0))
    static let trainingEdge = dynamic(light: (0.08, 0.55, 0.78), dark: (0.15, 0.55, 0.80))

    /// Outlines and the edge of neutral controls.
    static let border = dynamic(light: (0.898, 0.898, 0.898), dark: (0.24, 0.24, 0.26))
    static let borderEdge = dynamic(light: (0.80, 0.80, 0.80), dark: (0.17, 0.17, 0.18))
    /// Track behind progress bars and rings.
    /// The soft floor the logo lands on in the welcome animation (lighter than black in dark mode).
    static let floor = dynamic(light: (0.84, 0.84, 0.86), dark: (0.25, 0.25, 0.28))
    static let track = dynamic(light: (0.93, 0.93, 0.93), dark: (0.20, 0.20, 0.22))

    static let cardBackground = dynamic(light: (1, 1, 1), dark: (0.11, 0.11, 0.12))
    static let background = dynamic(light: (0.965, 0.965, 0.97), dark: (0, 0, 0))
    /// Anthracite for illustrations (adapts to dark mode).
    static let ink = dynamic(light: (0.16, 0.17, 0.19), dark: (0.86, 0.86, 0.88))
    /// Kept for illustrations: the soft orange fill.
    static let warmTint = accentSoft

    /// 2D body map: soft base, hairline outline, neutral inactive muscles.
    static let bodyBase = dynamic(light: (0.915, 0.92, 0.935), dark: (0.20, 0.205, 0.225))
    static let bodyOutline = dynamic(light: (0.70, 0.71, 0.74), dark: (0.40, 0.41, 0.44))
    /// Bold "ink" outline of the comic-style exercise graphic (same family as `bodyOutline`, darker).
    static let bodyInk = dynamic(light: (0.33, 0.34, 0.38), dark: (0.62, 0.63, 0.67))

    /// Central animation curves – screens use these instead of inventing their own.
    enum Motion {
        /// Selection, chips, small state changes.
        static let standard = Animation.spring(response: 0.35, dampingFraction: 0.85)
        /// Zoom / focus changes (body map Oben/Unten, cards sliding in).
        static let focus = Animation.spring(response: 0.45, dampingFraction: 0.82)
        /// The body map's 3D card flip.
        static let flip = Animation.spring(response: 0.6, dampingFraction: 0.8)
        /// Screen-to-screen steps (onboarding).
        static let step = Animation.spring(response: 0.5, dampingFraction: 0.86)
    }

    static let corner: CGFloat = 18
    static let spacing: CGFloat = 16
    /// The darker edge under 3D controls.
    static let lip: CGFloat = 4
    /// Minimum height for primary actions during a workout.
    static let bigButtonHeight: CGFloat = 58

    /// Light/dark colour. `nonisolated` + `@Sendable` on purpose: SwiftUI resolves colours on its
    /// async render thread, and a main-actor closure there trips Swift 6's isolation check (crash).
    nonisolated static func dynamic(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        let provider: @Sendable (UITraitCollection) -> UIColor = { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        }
        return Color(uiColor: UIColor(dynamicProvider: provider))
    }
}

/// Flat card with a 2 pt outline – no shadow, no tint.
struct Card<Content: View>: View {
    var padding: CGFloat = Theme.spacing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .cardSurface()
    }
}

extension View {
    /// White (dark: graphite) surface with the 2 pt outline used by every card.
    func cardSurface(corner: CGFloat = Theme.corner, highlighted: Bool = false) -> some View {
        background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(highlighted ? Theme.accent : Theme.border, lineWidth: 2))
    }
}

struct SectionLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.heavy))
            .foregroundStyle(.secondary)
            .tracking(0.8)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - 3D controls

/// Colour set of a 3D control: face, bottom edge, label.
struct ChunkyPalette {
    var face: Color
    var edge: Color
    var label: Color
    var outline: Color?

    static let primary = ChunkyPalette(face: Theme.accent, edge: Theme.accentEdge, label: .white)
    static let success = ChunkyPalette(face: Theme.positive, edge: Theme.positiveEdge, label: .white)
    static let gold = ChunkyPalette(face: Theme.gold, edge: Theme.goldEdge, label: .white)
    static let destructive = ChunkyPalette(face: Theme.negative, edge: Theme.negativeEdge, label: .white)
    static let training = ChunkyPalette(face: Theme.training, edge: Theme.trainingEdge, label: .white)
    static let neutral = ChunkyPalette(face: Theme.cardBackground, edge: Theme.border, label: .primary, outline: Theme.border)
    static let selected = ChunkyPalette(face: Theme.accentSoft, edge: Theme.accent, label: Theme.accent, outline: Theme.accent)
    static let disabled = ChunkyPalette(face: Theme.border, edge: Theme.borderEdge, label: Color.secondary)
}

/// Face + darker edge underneath; pressed, the face sinks onto the edge.
struct ChunkySurface<S: InsettableShape>: ViewModifier {
    var palette: ChunkyPalette
    var shape: S
    var isPressed: Bool
    var lip: CGFloat = Theme.lip

    func body(content: Content) -> some View {
        content
            .foregroundStyle(palette.label)
            .background {
                ZStack {
                    shape.fill(palette.edge).offset(y: isPressed ? 0 : lip)
                    shape.fill(palette.face)
                    if let outline = palette.outline { shape.strokeBorder(outline, lineWidth: 2) }
                }
            }
            .offset(y: isPressed ? lip : 0)
            .padding(.bottom, lip)
            .animation(.spring(response: 0.16, dampingFraction: 0.72), value: isPressed)
    }
}

extension View {
    func chunky<S: InsettableShape>(_ palette: ChunkyPalette, shape: S, pressed: Bool = false, lip: CGFloat = Theme.lip) -> some View {
        modifier(ChunkySurface(palette: palette, shape: shape, isPressed: pressed, lip: lip))
    }

    func chunky(_ palette: ChunkyPalette, corner: CGFloat = 16, pressed: Bool = false, lip: CGFloat = Theme.lip) -> some View {
        chunky(palette, shape: RoundedRectangle(cornerRadius: corner, style: .continuous), pressed: pressed, lip: lip)
    }
}

/// The app's button: a 3D key that presses down, with a light haptic.
struct ChunkyButtonStyle: ButtonStyle {
    enum Size { case large, compact }
    var palette: ChunkyPalette = .primary
    var size: Size = .large
    var fullWidth: Bool? = nil
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let large = size == .large
        configuration.label
            .font(large ? .headline.weight(.heavy) : .subheadline.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, large ? 18 : 12)
            .frame(maxWidth: (fullWidth ?? large) ? .infinity : nil,
                   minHeight: large ? Theme.bigButtonHeight - Theme.lip : 44 - 3)
            .contentShape(Rectangle())
            .chunky(isEnabled ? palette : .disabled, corner: large ? 16 : 13,
                    pressed: configuration.isPressed, lip: large ? Theme.lip : 3)
            .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: configuration.isPressed) { _, new in new }
    }
}

/// Big round 3D key (LOS).
struct ChunkyCircleButtonStyle: ButtonStyle {
    var diameter: CGFloat = 104
    var palette: ChunkyPalette = .primary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: diameter, height: diameter)
            .chunky(palette, shape: Circle(), pressed: configuration.isPressed, lip: 7)
            .sensoryFeedback(.impact(weight: .medium), trigger: configuration.isPressed) { _, new in new }
    }
}

typealias PrimaryButtonStyle = ChunkyButtonStyle

/// Compact neutral key (inline actions, steppers).
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ChunkyButtonStyle(palette: .neutral, size: .compact).makeBody(configuration: configuration)
    }
}

extension ButtonStyle where Self == ChunkyButtonStyle {
    static var primary: ChunkyButtonStyle { ChunkyButtonStyle() }
    static var success: ChunkyButtonStyle { ChunkyButtonStyle(palette: .success) }
    static func chunky(_ palette: ChunkyPalette, size: ChunkyButtonStyle.Size = .compact, fullWidth: Bool? = nil) -> ChunkyButtonStyle {
        ChunkyButtonStyle(palette: palette, size: size, fullWidth: fullWidth)
    }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

extension ButtonStyle where Self == ChunkyCircleButtonStyle {
    static func chunkyCircle(diameter: CGFloat = 104) -> ChunkyCircleButtonStyle { ChunkyCircleButtonStyle(diameter: diameter) }
}

/// A tappable tile (answers, chips, recent foods): neutral, or orange when selected.
struct ChunkyTileStyle: ButtonStyle {
    var isSelected = false
    var corner: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .chunky(isSelected ? .selected : .neutral, corner: corner, pressed: configuration.isPressed, lip: 3)
    }
}

extension ButtonStyle where Self == ChunkyTileStyle {
    static func tile(selected: Bool = false, corner: CGFloat = 16) -> ChunkyTileStyle { ChunkyTileStyle(isSelected: selected, corner: corner) }
}

/// Thick, flat progress bar with a highlight stripe (Duolingo-style).
struct ChunkyProgressBar: View {
    let value: Double
    var color: Color = Theme.accent
    var height: CGFloat = 12
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width * min(1, max(0, value))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                if value > 0 {
                    Capsule().fill(color)
                        .frame(width: max(height, width))
                        .overlay(alignment: .top) {
                            Capsule().fill(.white.opacity(0.3))
                                .frame(height: height * 0.28)
                                .padding(.horizontal, height * 0.5)
                                .padding(.top, height * 0.2)
                        }
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.8), value: value)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Large metric with a label, e.g. "48 min / Duration".
struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.weight(.heavy)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct EmptyHint: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .accessibilityElement(children: .combine)
    }
}

struct SyncStatusLabel: View {
    let status: SyncStatus

    var body: some View {
        Label(status.message, systemImage: status.symbol)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Sync-Status: \(status.message)")
    }
}

/// Selectable 3D chip used for multi-choice answers (days, goals, equipment).
struct ChoiceChip: View {
    let title: String
    var symbol: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.subheadline.weight(.bold)) }
                Text(title).font(.subheadline.weight(.bold)).lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 41)
        }
        .buttonStyle(.tile(selected: isSelected, corner: 14))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isSelected)
    }
}

/// Wrapping layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Horizontal bar for a strength region (1.0 = intermediate standard, bar full at 1.6).
struct StrengthBar: View {
    let label: String
    let symbol: String
    let index: Double
    var caption: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(label, systemImage: symbol).font(.subheadline.weight(.medium))
                Spacer()
                Text(StrengthLevel(index: index).displayName).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            ChunkyProgressBar(value: index / 1.6, height: 10)
            if let caption { Text(caption).font(.caption2).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(StrengthLevel(index: index).displayName), \(Int(index * 100)) Prozent des Standards")
    }
}

// MARK: - Sections, segments, themed system lists

/// A titled group of content on a card – the design-system replacement for `List` sections.
struct CardSection<Content: View, Trailing: View>: View {
    let title: String?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                HStack {
                    SectionLabel(title)
                    Spacer()
                    trailing
                }
                .padding(.horizontal, 4)
            }
            Card { content }
        }
    }
}

extension CardSection where Trailing == EmptyView {
    init(_ title: String?, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = EmptyView()
        self.content = content()
    }
}

/// A row inside a card: label left, value/control right, thin divider below (except the last).
struct CardRow<Value: View>: View {
    let title: String
    /// Optional explanation under the title (what exactly a setting does).
    var subtitle: String?
    var showsDivider = true
    @ViewBuilder var value: Value

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold))
                    if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 8)
                value
            }
            .frame(minHeight: 32)
            if showsDivider { Rectangle().fill(Theme.border).frame(height: 1.5) }
        }
    }
}

/// Segmented choice as 3D tiles (replaces the grey system segmented control).
struct SegmentTiles<Option: Hashable>: View {
    let options: [Option]
    let title: (Option) -> String
    @Binding var selection: Option

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.self) { option in
                Button { withAnimation(Theme.Motion.standard) { selection = option } } label: {
                    Text(title(option)).font(.subheadline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 38)
                }
                .buttonStyle(.tile(selected: selection == option, corner: 12))
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }
    }
}

extension View {
    /// System lists/forms in the app's colours: app background, accent tint, rounded type.
    /// For screens that still use `List`/`Form` (search results, long editors).
    func themedList() -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.background)
            .tint(Theme.accent)
            .listRowSeparatorTint(Theme.border)
    }
}

extension Color {
    /// The same colour, darker – the 3D edge under a face (works for dynamic light/dark colours).
    /// `nonisolated` + `@Sendable` like `Theme.dynamic`: SwiftUI resolves colours on its render thread,
    /// a main-actor provider would trip Swift 6's isolation check and crash the app.
    nonisolated func edge(_ amount: CGFloat = 0.25) -> Color {
        let source = UIColor(self)
        let provider: @Sendable (UITraitCollection) -> UIColor = { traits in
            let base = source.resolvedColor(with: traits)
            var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
            guard base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else { return base }
            return UIColor(hue: hue, saturation: min(1, saturation * 1.05), brightness: brightness * (1 - amount), alpha: alpha)
        }
        return Color(uiColor: UIColor(dynamicProvider: provider))
    }
}

/// A colourful 3D icon (Duolingo/Yazio): a soft tinted face on a darker edge, a big SF Symbol
/// "extruded" by a darker copy underneath and a small highlight. Flat colours only.
/// Design rules: docs/design-prinzipien.md (§ Icons).
struct IconTile: View {
    let symbol: String
    let tint: Color
    /// Second colour for two-layer symbols (moon + stars, carrot + leaves).
    var accent: Color?
    var size: CGFloat = 48
    /// Small equipment badge bottom right (e.g. "gearshape.fill" for a machine).
    var badge: String?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let corner = size * 0.3
        let dark = colorScheme == .dark
        ZStack {
            // Edge: in dark mode brighter and more saturated, otherwise it disappears on black.
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(dark ? tint.opacity(0.55) : tint.edge(0.45).opacity(0.55))
                .offset(y: size * 0.07)
            RoundedRectangle(cornerRadius: corner, style: .continuous).fill(Theme.cardBackground)
            RoundedRectangle(cornerRadius: corner, style: .continuous).fill(tint.opacity(dark ? 0.34 : 0.2))
            if dark {
                RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(tint.opacity(0.5), lineWidth: 1)
            }
            Capsule().fill(.white.opacity(dark ? 0.28 : 0.35))
                .frame(width: size * 0.32, height: size * 0.09)
                .offset(x: -size * 0.18, y: -size * 0.33)
            symbolImage.foregroundStyle(dark ? Color.black.opacity(0.55) : tint.edge(0.4)).offset(y: size * 0.045)
            symbolImage
                .symbolRenderingMode(accent == nil ? .monochrome : .palette)
                .foregroundStyle(tint, accent ?? tint)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            if let badge {
                Image(systemName: badge)
                    .font(.system(size: size * 0.2, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: size * 0.36, height: size * 0.36)
                    .background(Circle().fill(tint.edge(0.2)))
                    .overlay(Circle().strokeBorder(Theme.cardBackground, lineWidth: max(1.5, size * 0.04)))
                    .offset(x: size * 0.08, y: size * 0.08)
            }
        }
        .padding(.bottom, size * 0.07)
        .accessibilityHidden(true)
    }

    private var symbolImage: some View {
        Image(systemName: symbol).font(.system(size: size * 0.5, weight: .bold))
    }
}
