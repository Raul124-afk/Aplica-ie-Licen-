import SwiftUI
import UIKit

// UIViewControllerRepresentable integrează camera din UIKit într-un ecran SwiftUI.
struct CapturaFotografie: UIViewControllerRepresentable {
    let laConfirmare: (UIImage?) -> Void
    let laAnulare: () -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.cameraCaptureMode = .photo
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordonator {
        Coordonator(laConfirmare: laConfirmare, laAnulare: laAnulare)
    }

    // Delegate primește fotografia abia după ce utilizatorul apasă „Use Photo”.
    final class Coordonator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let laConfirmare: (UIImage?) -> Void
        private let laAnulare: () -> Void

        init(laConfirmare: @escaping (UIImage?) -> Void, laAnulare: @escaping () -> Void) {
            self.laConfirmare = laConfirmare
            self.laAnulare = laAnulare
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            laConfirmare(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            laAnulare()
        }
    }

    nonisolated static func pregateste(_ imagine: UIImage, nume: String) throws -> PhotoUpload {
        let latime = imagine.size.width * imagine.scale
        let inaltime = imagine.size.height * imagine.scale
        let laturaMaxima = max(latime, inaltime)
        guard latime > 0, inaltime > 0, laturaMaxima.isFinite else {
            throw PhotoImportError.unreadable
        }

        // Păstrăm proporțiile și orientarea, limitând rezoluția la 4096 px pe latura lungă.
        // scale = 1 exprimă dimensiunea rezultatului direct în pixeli.
        let raport = min(1, 4096 / laturaMaxima)
        let dimensiune = CGSize(
            width: max(1, (latime * raport).rounded()),
            height: max(1, (inaltime * raport).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: dimensiune, format: format)
        let dateJPEG = renderer.jpegData(withCompressionQuality: 0.9) { _ in
            imagine.draw(in: CGRect(origin: .zero, size: dimensiune))
        }
        guard !dateJPEG.isEmpty else { throw PhotoImportError.unreadable }
        guard dateJPEG.count <= 30 * 1024 * 1024 else { throw PhotoImportError.tooLarge }
        return PhotoUpload(filename: nume + ".jpg", mediaType: "image/jpeg", data: dateJPEG)
    }
}
