import PhotosUI
import SwiftUI
import UIKit

/// The daily progress photo in as few taps as possible: the camera opens straight away.
/// Photos are saved privately inside the app (never to the camera roll) with complete file protection.
struct PhotoCaptureView: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    /// Front is the daily photo; side and back are optional extras.
    var view: PhotoView = .front
    @AppStorage("photos.alignmentGuide") private var showGuide = true
    @State private var picked: PhotosPickerItem?
    @State private var error: String?

    init(view: PhotoView = .front) { self.view = view }

    /// The last photo of this view, shown faintly over the camera so you can line up the same way.
    private var guide: UIImage? {
        guard showGuide, let last = ProgressPhotoStore.photos.filter({ $0.view == view }).max(by: { $0.taken < $1.taken }) else { return nil }
        return UIImage(contentsOfFile: last.url.path)
    }

    var body: some View {
        Group {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                CameraPicker(guide: guide) { image in
                    if let image, let data = image.jpegData(compressionQuality: 0.85) { save(data) } else { dismiss() }
                }
                .ignoresSafeArea()
            } else {
                NavigationStack {
                    VStack(spacing: Spacing.m) {
                        Image(systemName: "camera").font(.system(size: 44)).foregroundStyle(Palette.textTertiary)
                        Text("The camera isn't available here. Choose a photo instead; it's copied privately into the app.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Palette.textSecondary)
                        PhotosPicker("Choose a photo", selection: $picked, matching: .images)
                            .buttonStyle(PrimaryButtonStyle())
                        if let error { Text(error).foregroundStyle(Palette.warning) }
                    }
                    .padding(Spacing.page)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .pageBackground()
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                }
            }
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { save(data) } else { error = "Couldn't load that photo." }
            }
        }
    }

    private func save(_ data: Data) {
        // The date preview never writes real records.
        guard life.isLive else { return dismiss() }
        do {
            try ProgressPhotoStore.saveReplacing(data, date: life.now(), view: view)
            life.photoTaken()
            dismiss()
        } catch {
            self.error = "Couldn't save the photo."
        }
    }
}

private struct CameraPicker: UIViewControllerRepresentable {
    var guide: UIImage?
    let done: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraDevice = .front
        picker.delegate = context.coordinator
        if let guide {
            // The front camera preview is mirrored, so the guide is too. It never takes touches.
            let overlay = UIImageView(image: guide)
            overlay.contentMode = .scaleAspectFit
            overlay.alpha = 0.28
            overlay.isUserInteractionEnabled = false
            let bounds = UIScreen.main.bounds
            // Roughly the preview area: 4:3 below the top bar.
            let height = bounds.width * 4 / 3
            overlay.frame = CGRect(x: 0, y: max(0, (bounds.height - height) / 2 - 40), width: bounds.width, height: height)
            overlay.transform = CGAffineTransform(scaleX: -1, y: 1)
            picker.cameraOverlayView = overlay
        }
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
