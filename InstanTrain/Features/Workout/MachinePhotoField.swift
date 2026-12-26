import PhotosUI
import SwiftUI

/// "Fotografieren": the exercise block itself becomes the camera – live preview with a frame for the
/// machine, a big shutter key, "Aus Fotos" and "Abbrechen". No full-screen picker, no extra screen.
/// Without a camera (simulator) or permission it falls back to picking a photo.
struct MachinePhotoField: View {
    let onPhoto: (UIImage) -> Void
    let onCancel: () -> Void

    private enum CameraState: Equatable {
        case starting, live
        case unavailable(String)
    }

    @State private var camera = MachineCamera()
    @State private var state: CameraState = .starting
    @State private var pickerItem: PhotosPickerItem?
    @State private var isCapturing = false
    @State private var shutterCount = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black)
                switch state {
                case .live:
                    CameraPreview(session: camera.session)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityLabel("Kamerabild")
                    frameGuide
                case .starting:
                    ProgressView().tint(.white)
                case .unavailable(let text):
                    VStack(spacing: 10) {
                        IconTile(symbol: "camera.fill", tint: Theme.positive, size: 48)
                        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .multilineTextAlignment(.center).padding(.horizontal, 24)
                    }
                }
            }
            .frame(height: 300)
            .overlay(alignment: .top) {
                Text("Schild oder Maschine ins Bild")
                    .font(.caption.weight(.heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(.top, 10)
                    .opacity(state == .live ? 1 : 0)
            }
            .overlay(alignment: .bottom) {
                if state == .live { shutter.padding(.bottom, 14) }
            }

            HStack(spacing: 8) {
                PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                    Label("Aus Fotos", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(.chunky(state == .live ? .neutral : .primary, size: .compact))
                Spacer()
                Button("Abbrechen", action: onCancel)
                    .buttonStyle(.chunky(.neutral, size: .compact))
            }
        }
        .task { await startCamera() }
        .onDisappear { camera.stop() }
        .sensoryFeedback(.impact(weight: .medium), trigger: shutterCount)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let picked = UIImage(data: data) {
                    onPhoto(picked)
                }
                pickerItem = nil
            }
        }
    }

    /// Four corner brackets – where the machine or its name plate should be.
    private var frameGuide: some View {
        GeometryReader { proxy in
            let inset: CGFloat = 28, length: CGFloat = 28
            let rect = CGRect(origin: .zero, size: proxy.size).insetBy(dx: inset, dy: inset + 14)
            Path { path in
                for (corner, dx, dy) in [(CGPoint(x: rect.minX, y: rect.minY), 1.0, 1.0), (CGPoint(x: rect.maxX, y: rect.minY), -1.0, 1.0),
                                         (CGPoint(x: rect.minX, y: rect.maxY), 1.0, -1.0), (CGPoint(x: rect.maxX, y: rect.maxY), -1.0, -1.0)] {
                    path.move(to: CGPoint(x: corner.x + dx * length, y: corner.y))
                    path.addLine(to: corner)
                    path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * length))
                }
            }
            .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }

    private var shutter: some View {
        Button {
            Task { await capture() }
        } label: {
            ZStack {
                Circle().fill(.white).frame(width: 64, height: 64)
                Circle().strokeBorder(Theme.accent, lineWidth: 5).frame(width: 76, height: 76)
                if isCapturing { ProgressView().tint(Theme.accent) }
            }
            .frame(width: 80, height: 80)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isCapturing)
        .scaleEffect(isCapturing && !reduceMotion ? 0.92 : 1)
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: isCapturing)
        .accessibilityLabel("Foto aufnehmen")
        .accessibilityHint("Erkennt die Maschine. Das Foto bleibt auf deinem Gerät.")
    }

    private func startCamera() async {
        guard CameraAccess.isAvailable else {
            state = .unavailable("Hier gibt es keine Kamera – wähle ein Foto der Maschine aus.")
            return
        }
        guard await CameraAccess.request() else {
            state = .unavailable("Kein Kamerazugriff. Erlaube ihn in den iOS-Einstellungen – oder wähle ein Foto aus.")
            return
        }
        state = await camera.start() ? .live : .unavailable("Die Kamera konnte nicht starten – wähle ein Foto aus.")
    }

    private func capture() async {
        guard !isCapturing else { return }
        isCapturing = true
        shutterCount += 1
        let image = await camera.capture()
        isCapturing = false
        if let image {
            camera.stop()
            onPhoto(image)
        }
    }
}
