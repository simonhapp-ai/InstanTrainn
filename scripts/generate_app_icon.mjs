// Generates the InstanTrain logo (concept 9.3) from one geometry:
//   InstanTrain/Resources/AppIcon.icon      – layered Icon Composer document (Liquid Glass, iOS 26+;
//                                             Xcode derives the flat icons for older iOS versions)
//   design/app-icon/InstanTrain-logo.svg    – flat logo on white (marketing, docs)
//   InstanTrain/Core/DesignSystem/LogoMark.swift – the same mark as a native SwiftUI view
//
// Usage: npm run gen:icon
// The mark is an isometric "T": its crossbar is an arrow pointing up and to the right, the stem is
// a column with a lighter left and a darker right face, two "speed" pieces form the broken left arm.
// All slanted edges run at 30° (isometric), white gaps separate the pieces.

import { mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const t = Math.tan(Math.PI / 6);
const cos30 = Math.cos(Math.PI / 6);

// --- Geometry in design units (traced from the concept, then made isometric) ---------------------
const shaftUpper = (x) => 490 - t * (x - 385);
const shaftLower = (x) => 565 - t * (x - 385);
const shaftAxis = (x) => (shaftUpper(x) + shaftLower(x)) / 2;
const R = [cos30, -0.5]; // along the arrow (up-right)
const N = [0.5, cos30]; // perpendicular to it (down-right)
const along = (p, v, d) => [p[0] + v[0] * d, p[1] + v[1] * d];

const base = [590, shaftAxis(590)]; // centre of the arrowhead base
const halfShaft = ((shaftLower(0) - shaftUpper(0)) / 2) * cos30;
const tip = along(base, R, 162);
const headTop = along(base, N, -92);
const headBottom = along(base, N, 92);
const shaftStart = 385;

const stemFront = 500; // x of the column's front edge
const gap = 12; // white gap between the faces
const stemTop = (x) => shaftLower(x) + 16;
const bottomLeft = (x) => 765 - t * (stemFront - x);
const bottomRight = (x) => 765 - t * (x - stemFront);
const foot = 50;

const L = stemFront - gap / 2;
const Rx = stemFront + gap / 2;

// tone: light = surfaces facing the light (top/left), mid = accent, dark = shaded side
const pieces = [
  {
    name: 'arrow-top', layer: 'arrow', tone: 'light',
    points: [[shaftStart, shaftUpper(shaftStart)], along(base, N, -halfShaft), headTop, tip, [shaftStart, shaftAxis(shaftStart)]],
  },
  {
    name: 'arrow-bottom', layer: 'arrow', tone: 'dark',
    points: [[shaftStart, shaftAxis(shaftStart)], tip, headBottom, along(base, N, halfShaft), [shaftStart, shaftLower(shaftStart)]],
  },
  {
    name: 'stem-left', layer: 'stem', tone: 'mid',
    points: [[430, stemTop(430)], [L, stemTop(L)], [L, bottomLeft(L)], [400, bottomLeft(400)], [400, bottomLeft(400) - foot], [430, bottomLeft(430) - foot]],
  },
  {
    name: 'stem-right', layer: 'stem', tone: 'dark',
    points: [[Rx, stemTop(Rx)], [570, stemTop(570)], [570, bottomRight(570) - foot], [600, bottomRight(600) - foot], [600, bottomRight(600)], [Rx, bottomRight(Rx)]],
  },
  {
    name: 'speed-bar', layer: 'stem', tone: 'light',
    points: [[328, shaftUpper(328) - 42], [478, shaftUpper(478) - 42], [478, shaftUpper(478) - 18], [328, shaftUpper(328) - 18]],
  },
  {
    name: 'speed-block', layer: 'stem', tone: 'mid',
    points: [[328, shaftUpper(328)], [366, shaftUpper(366)], [366, shaftUpper(366) + 85], [328, shaftUpper(328) + 85]],
  },
];

const tones = {
  // More saturated than the UI accent (#FF6B2E): Liquid Glass lightens the layers.
  light: { hex: '#FF8A1F', rgb: [1.0, 0.541, 0.122] },
  mid: { hex: '#FF6A00', rgb: [1.0, 0.416, 0.0] },
  dark: { hex: '#E04A00', rgb: [0.878, 0.29, 0.0] },
};

// --- Fit into the 1024 pt icon canvas --------------------------------------------------------------
const all = pieces.flatMap((p) => p.points);
const minX = Math.min(...all.map((p) => p[0])), maxX = Math.max(...all.map((p) => p[0]));
const minY = Math.min(...all.map((p) => p[1])), maxY = Math.max(...all.map((p) => p[1]));
const canvas = 1024;
const markHeight = 600; // ~59 % of the canvas, inside Apple's icon grid
const scale = markHeight / (maxY - minY);
const offset = [canvas / 2 - ((minX + maxX) / 2) * scale, canvas / 2 - ((minY + maxY) / 2) * scale];
const toCanvas = ([x, y]) => [x * scale + offset[0], y * scale + offset[1]];
const fmt = (n) => Number(n.toFixed(2));

const polygon = (piece) =>
  `  <polygon fill="${tones[piece.tone].hex}" points="${piece.points.map(toCanvas).map((p) => p.map(fmt).join(',')).join(' ')}"/>`;
const svg = (body, background) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="${canvas}" height="${canvas}" viewBox="0 0 ${canvas} ${canvas}">\n` +
  (background ? `  <rect width="${canvas}" height="${canvas}" fill="${background}"/>\n` : '') +
  `${body.join('\n')}\n</svg>\n`;

// --- Icon Composer document ------------------------------------------------------------------------
const iconDir = join(root, 'InstanTrain/Resources/AppIcon.icon');
rmSync(iconDir, { recursive: true, force: true });
mkdirSync(join(iconDir, 'Assets'), { recursive: true });
for (const layer of ['arrow', 'stem']) {
  writeFileSync(join(iconDir, 'Assets', `${layer}.svg`), svg(pieces.filter((p) => p.layer === layer).map(polygon)));
}
const group = (name, layer, shadowOpacity) => ({
  layers: [{ glass: true, hidden: false, 'image-name': `${layer}.svg`, name: layer, position: { scale: 1, 'translation-in-points': [0, 0] } }],
  name,
  shadow: { kind: 'layer-color', opacity: shadowOpacity },
  translucency: { enabled: false, value: 0.5 },
});
const icon = {
  fill: { solid: 'extended-srgb:1.00000,1.00000,1.00000,1.00000' },
  // First group = front-most: the arrow floats above the column.
  groups: [group('Arrow', 'arrow', 0.5), group('Column', 'stem', 0.35)],
  'supported-platforms': { squares: 'shared' },
};
writeFileSync(join(iconDir, 'icon.json'), JSON.stringify(icon, null, 2) + '\n');

// --- Flat logo ---------------------------------------------------------------------------------------
mkdirSync(join(root, 'design/app-icon'), { recursive: true });
writeFileSync(join(root, 'design/app-icon/InstanTrain-logo.svg'), svg(pieces.map(polygon), '#FFFFFF'));

// --- SwiftUI ---------------------------------------------------------------------------------------
const w = maxX - minX, h = maxY - minY;
const unit = ([x, y]) => `CGPoint(x: ${((x - minX) / w).toFixed(4)}, y: ${((y - minY) / h).toFixed(4)})`;
const swift = `// Generated by scripts/generate_app_icon.mjs – do not edit by hand (npm run gen:icon).
import SwiftUI

/// The InstanTrain mark (app icon concept 9.3): an isometric "T" whose crossbar is an arrow pointing up.
struct LogoMark: View {
    var body: some View {
        ZStack {
            ForEach(LogoGeometry.pieces.indices, id: \\.self) { index in
                let piece = LogoGeometry.pieces[index]
                LogoPiece(points: piece.points).fill(piece.tone.color)
            }
        }
        .aspectRatio(LogoGeometry.aspectRatio, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

nonisolated enum LogoTone: Sendable {
    case light, mid, dark

    var color: Color {
        switch self {
${Object.entries(tones).map(([k, v]) => `        case .${k}: Color(red: ${v.rgb[0]}, green: ${v.rgb[1]}, blue: ${v.rgb[2]})`).join('\n')}
        }
    }
}

nonisolated struct LogoPiece: Shape {
    /// Corner points in 0…1 of the mark's bounding box.
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) })
        path.closeSubpath()
        return path
    }
}

nonisolated enum LogoGeometry {
    static let aspectRatio: CGFloat = ${(w / h).toFixed(4)}
    static let pieces: [(tone: LogoTone, points: [CGPoint])] = [
${pieces.map((p) => `        (.${p.tone}, [${p.points.map(unit).join(', ')}]), // ${p.name}`).join('\n')}
    ]
}
`;
writeFileSync(join(root, 'InstanTrain/Core/DesignSystem/LogoMark.swift'), swift);

console.log(`Logo: ${pieces.length} pieces, scale ${scale.toFixed(3)}, bbox ${fmt(w * scale)}×${fmt(h * scale)} pt`);
