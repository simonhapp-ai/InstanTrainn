import PhotosUI
import SwiftUI

/// Round avatar: the photo, or the initials (person symbol without a name), with the 3D rim.
struct ProfileAvatar: View {
    let image: UIImage?
    var name: String?
    var size: CGFloat = 96

    var body: some View {
        ZStack {
            Circle().fill(Theme.accentSoft)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let initials {
                Text(initials).font(.system(size: size * 0.38, weight: .heavy, design: .rounded)).foregroundStyle(Theme.accent)
            } else {
                Image(systemName: "person.fill").font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(Theme.accent)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Theme.accent, lineWidth: max(2, size * 0.03)))
        .background(Circle().fill(Theme.accentEdge).offset(y: size * 0.04))
        .accessibilityLabel(image == nil ? "Kein Profilfoto" : "Profilfoto")
    }

    private var initials: String? {
        guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let parts = name.split(separator: " ").prefix(2)
        return parts.compactMap(\.first).map(String.init).joined().uppercased()
    }
}

/// Take a photo (asks for the camera first, with a short reason) or pick one from Photos
/// (the system picker: the app only sees the chosen photo, no library permission needed).
struct ProfilePhotoPicker: View {
    let userId: UUID?
    var name: String?
    var avatarSize: CGFloat = 120
    @Environment(AppModel.self) private var model
    @State private var pickerItem: PhotosPickerItem?
    @State private var isShowingCamera = false
    @State private var cameraMessage: String?

    var body: some View {
        let photos = model.photos
        let image = photos.image(for: userId)
        VStack(spacing: 18) {
            ProfileAvatar(image: image, name: name, size: avatarSize)
                .frame(maxWidth: .infinity)
                .animation(Theme.Motion.standard, value: photos.revision)
            VStack(spacing: 10) {
                Button {
                    Task { await openCamera() }
                } label: {
                    Label("Foto aufnehmen", systemImage: "camera.fill")
                }
                .buttonStyle(.chunky(.primary, size: .compact, fullWidth: true))
                .disabled(!CameraAccess.isAvailable)
                PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                    Label("Aus Fotos wählen", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(.chunky(.neutral, size: .compact, fullWidth: true))
                if image != nil {
                    Button("Foto entfernen", role: .destructive) { photos.remove(for: userId) }
                        .font(.subheadline.weight(.semibold))
                }
            }
            permissionsCard
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let picked = UIImage(data: data) {
                    photos.save(picked, for: userId)
                }
                pickerItem = nil
            }
        }
        .fullScreenCover(isPresented: $isShowingCamera) {
            CameraCapture { captured in
                if let captured { photos.save(captured, for: userId) }
                isShowingCamera = false
            }
            .ignoresSafeArea()
        }
    }

    private var permissionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            permissionRow(symbol: "camera.fill", title: "Kamera", detail: cameraDetail, granted: CameraAccess.status == .authorized)
            permissionRow(symbol: "photo.fill", title: "Fotos",
                          detail: "Kein Vollzugriff nötig – die App sieht nur das Foto, das du auswählst.", granted: true)
            Label("Dein Foto bleibt auf diesem Gerät.", systemImage: "lock.fill")
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    private var cameraDetail: String {
        if let cameraMessage { return cameraMessage }
        if !CameraAccess.isAvailable { return "Auf diesem Gerät gibt es keine Kamera – wähle ein Foto aus." }
        return switch CameraAccess.status {
        case .authorized: "Erlaubt – für Profilfoto und Fotos deiner Trainingsgeräte."
        case .denied, .restricted: "Nicht erlaubt – änderbar in den iOS-Einstellungen."
        default: "Wird gefragt, wenn du ein Foto aufnimmst – fürs Profilfoto oder dein Trainingsgerät."
        }
    }

    private func permissionRow(symbol: String, title: String, detail: String, granted: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.bold))
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if granted { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.positive) }
        }
        .accessibilityElement(children: .combine)
    }

    private func openCamera() async {
        if await CameraAccess.request() {
            cameraMessage = nil
            isShowingCamera = true
        } else {
            cameraMessage = "Kein Kamerazugriff – erlaube ihn in den iOS-Einstellungen oder wähle ein Foto aus."
        }
    }
}

/// The system camera: front camera with a square crop for the avatar, the back camera without
/// cropping for machines and exercise setups.
struct CameraCapture: UIViewControllerRepresentable {
    var front = true
    let onFinish: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        if front, UIImagePickerController.isCameraDeviceAvailable(.front) { picker.cameraDevice = .front }
        picker.allowsEditing = front
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void
        init(onFinish: @escaping (UIImage?) -> Void) { self.onFinish = onFinish }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish((info[.editedImage] ?? info[.originalImage]) as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onFinish(nil) }
    }
}
