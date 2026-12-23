import AVFoundation
import MoneyCore
import MoneyStorage
import PhotosUI
import SwiftUI

/// What is on a form, and the ways to add more.
struct PhotoChoices: View {
    let photoIDs: [UUID]
    let onCamera: () -> Void
    let onLibrary: () -> Void
    let onRemove: (UUID) -> Void

    var body: some View {
        let left = LedgerEntry.mostPhotos - photoIDs.count
        VStack(alignment: .leading, spacing: 10) {
            Text("Photos").textStyle(.title).foregroundStyle(Color.textPrimary).frame(minHeight: 24).accessibilityAddTraits(.isHeader)
            if !photoIDs.isEmpty {
                HStack(spacing: 10) {
                    ForEach(Array(photoIDs.enumerated()), id: \.element) { index, id in
                        PhotoThumbnail(id: id)
                            .accessibilityLabel("Photo \(index + 1) of \(photoIDs.count)")
                            .overlay(alignment: .topTrailing) {
                                Button { onRemove(id) } label: {
                                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                        .frame(width: 24, height: 24).background(.black.opacity(0.6), in: Circle())
                                        .frame(width: 44, height: 44).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove photo \(index + 1)")
                                .offset(x: 6, y: -6)
                            }
                    }
                }
                .padding(.vertical, 6)
            }
            if left > 0 {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    ChoiceRow(title: "Take a photo", detail: "Such as the bill", symbol: "camera.fill", color: .iconViolet, action: onCamera)
                }
                ChoiceRow(title: "Choose from your library", detail: "The app only gets what you pick", symbol: "photo.fill", color: .iconBlue, action: onLibrary)
            } else {
                Text("An entry can have \(LedgerEntry.mostPhotos) photos.").textStyle(.label).foregroundStyle(Color.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small square of a picture, or a sign that it isn't on this iPhone.
struct PhotoThumbnail: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.displayScale) private var scale
    let id: UUID
    var size: CGFloat = 76
    @State private var image: CGImage?
    @State private var isMissing = false

    var body: some View {
        // As an overlay the picture can't make the square, and so its tap area, larger.
        Color.track.overlay {
            if let image {
                Image(decorative: image, scale: scale).resizable().scaledToFill()
            } else if isMissing {
                Image(systemName: "photo.badge.exclamationmark").font(.system(size: 22)).foregroundStyle(Color.textSecondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityValue(isMissing ? "Not on this iPhone" : "")
        .task(id: id) {
            // Twice the square, because the short side of the picture has to fill it.
            let (photos, id, longest) = (store.photos, id, Int(size * scale) * 2)
            image = await Task.detached(priority: .userInitiated) { photos.data(id).flatMap { Photo.image($0, upTo: longest) } }.value
            isMissing = image == nil
        }
    }
}

extension MoneyStore {
    /// Makes pictures ready and saves them, away from the screen. Returns the IDs of those that could be read.
    func addPhotos(_ files: [Data]) async -> [UUID] {
        let photos = photos
        return await Task.detached(priority: .userInitiated) { files.compactMap { try? photos.add(Photo.prepared($0)) } }.value
    }
}

/// Apple's own camera, for one picture.
struct Camera: UIViewControllerRepresentable {
    let onPhoto: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    /// False when the user said no before. iOS then shows only black.
    static var isAllowed: Bool { ![.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator { image in
            // Only passes it on. It is made smaller and saved elsewhere.
            if let data = image?.jpegData(compressionQuality: 0.9) { onPhoto(data) }
            dismiss()
        }
    }

    @MainActor final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onDone: (UIImage?) -> Void
        init(onDone: @escaping (UIImage?) -> Void) { self.onDone = onDone }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onDone(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onDone(nil) }
    }
}
