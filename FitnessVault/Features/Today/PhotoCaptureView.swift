import PhotosUI
import SwiftUI
import UIKit

/// The daily progress photo in as few taps as possible: the camera opens straight away.
/// Photos are saved privately inside the app (never to the camera roll) with complete file protection.
struct PhotoCaptureView: View {
    @Environment(LifeModel.self) private var life
    @Environment(\.dismiss) private var dismiss
    @State private var picked: PhotosPickerItem?
    @State private var error: String?

    var body: some View {
        Group {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                CameraPicker { image in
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
            _ = try ProgressPhotoStore.save(data, date: life.now())
            life.photoTaken()
            dismiss()
        } catch {
            self.error = "Couldn't save the photo."
        }
    }
}

private struct CameraPicker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraDevice = .front
        picker.delegate = context.coordinator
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
