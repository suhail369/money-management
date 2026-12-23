import MoneyCore
import MoneyStorage
import SwiftUI

/// The photos of an entry, and the one to start with.
struct ShownPhotos: Identifiable {
    let id = UUID()
    let entry: LedgerEntry
    let first: UUID
}

/// Fills the screen with one photo at a time, to zoom, share or remove.
struct PhotoViewer: View {
    @Environment(MoneyStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let entry: LedgerEntry
    @State private var shown: UUID

    init(_ photos: ShownPhotos) {
        entry = photos.entry
        _shown = State(initialValue: photos.first)
    }

    var body: some View {
        let number = (entry.photoIDs.firstIndex(of: shown) ?? 0) + 1
        TabView(selection: $shown) {
            ForEach(Array(entry.photoIDs.enumerated()), id: \.element) { index, id in
                PhotoPage(id: id, label: "Photo \(index + 1) of \(entry.photoIDs.count)").tag(id)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .ignoresSafeArea()
        .overlay(alignment: .top) {
            HStack(spacing: 10) {
                if entry.photoIDs.count > 1 {
                    Text("\(number) of \(entry.photoIDs.count)").textStyle(.label).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(minHeight: 44).background(.black.opacity(0.55), in: Capsule())
                        .accessibilityHidden(true)
                }
                Spacer()
                SharePhoto(id: shown, name: store.title(of: EntryTemplate(entry)))
                button("trash", "Remove photo", action: remove)
                button("xmark", "Close") { dismiss() }
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden()
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { ViewerIcon(symbol: symbol) }.buttonStyle(.plain).accessibilityLabel(label)
    }

    private func remove() {
        dismiss()
        router.attempt {
            let undo = store.undo(of: entry.id), old = entry
            router.opened = try store.removePhoto(shown, from: entry.id)
            router.say("Photo removed") { [store, router] in
                router.attempt {
                    try store.send(undo)
                    if router.opened?.id == old.id { router.opened = old }
                }
            }
        }
    }
}

private struct ViewerIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(.white)
            .frame(width: 44, height: 44).background(.black.opacity(0.55), in: Circle()).contentShape(Circle())
    }
}

private struct SharePhoto: View {
    @Environment(MoneyStore.self) private var store
    let id: UUID
    let name: String
    @State private var file: URL?

    var body: some View {
        // Holds its place, because a view with nothing in it never starts getting the file.
        ZStack {
            Color.clear
            if let file { ShareLink(item: file) { ViewerIcon(symbol: "square.and.arrow.up") }.buttonStyle(.plain).accessibilityLabel("Share photo") }
        }
        .frame(width: 44, height: 44)
        .task(id: id) {
            file = nil
            let (photos, id) = (store.photos, id)
            // A name with a slash would be a folder.
            let title = "\(name.replacing("/", with: "-").replacing(":", with: "-").prefix(60)).jpg"
            file = await Task.detached { photos.data(id).flatMap(Photo.forSharing).flatMap { try? SharedFiles.save($0, name: title) } }.value
        }
        .onDisappear { SharedFiles.clear() }
    }
}

private struct PhotoPage: View {
    @Environment(MoneyStore.self) private var store
    let id: UUID
    let label: String
    @State private var image: UIImage?
    @State private var isMissing = false

    var body: some View {
        ZStack {
            if let image {
                ZoomableImage(image: image, label: label).ignoresSafeArea()
            } else if isMissing {
                VStack(spacing: 10) {
                    Image(systemName: "photo.badge.exclamationmark").font(.system(size: 34)).accessibilityHidden(true)
                    Text("This photo isn't on this iPhone. Restoring a backup together with its “MyMoney photos” folder brings it back.")
                        .textStyle(.body).multilineTextAlignment(.center)
                }
                .foregroundStyle(.white)
                .padding(Metrics.margin * 1.5)
            } else {
                ProgressView().tint(.white)
            }
        }
        .task(id: id) {
            let (photos, id) = (store.photos, id)
            image = await Task.detached(priority: .userInitiated) { photos.data(id).flatMap { Photo.image($0, upTo: 2_000) }.map { UIImage(cgImage: $0) } }.value
            isMissing = image == nil
        }
    }
}

/// Pinch or double-tap to zoom, as in the Photos app.
private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    let label: String

    func makeUIView(context: Context) -> ZoomView { ZoomView(image) }

    func updateUIView(_ view: ZoomView, context: Context) { view.picture.accessibilityLabel = label }

    final class ZoomView: UIScrollView, UIScrollViewDelegate {
        let picture: UIImageView

        init(_ image: UIImage) {
            picture = UIImageView(image: image)
            super.init(frame: .zero)
            picture.contentMode = .scaleAspectFit
            picture.isAccessibilityElement = true
            picture.accessibilityTraits = .image
            addSubview(picture)
            (delegate, maximumZoomScale) = (self, 5)
            (showsHorizontalScrollIndicator, showsVerticalScrollIndicator, contentInsetAdjustmentBehavior) = (false, false, .never)
            let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom))
            doubleTap.numberOfTapsRequired = 2
            addGestureRecognizer(doubleTap)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            // Only while it isn't zoomed, or it would jump back.
            if zoomScale == 1, picture.frame.size != bounds.size { (picture.frame, contentSize) = (CGRect(origin: .zero, size: bounds.size), bounds.size) }
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

        @objc private func toggleZoom(_ tap: UITapGestureRecognizer) {
            guard zoomScale == 1 else { return setZoomScale(1, animated: true) }
            let point = tap.location(in: picture), size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
            zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}
