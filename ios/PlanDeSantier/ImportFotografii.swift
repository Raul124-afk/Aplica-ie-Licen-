import Foundation
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// LocalizedError permite să definim errorDescription. Interfața
// poate citi mesajul erorii prin localizedDescription.
enum PhotoImportError: LocalizedError {
    case unreadable
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .unreadable: return "Fotografia selectată nu poate fi citită."
        case .tooLarge: return "Fotografia depășește limita de 30 MB."
        }
    }
}

// Pregătește fișierul ales din biblioteca iOS. Metoda static se
// apelează direct pe PhotoImport. async permite așteptarea fișierului,
// de exemplu când iOS trebuie să îl descarce din iCloud.
enum PhotoImport {
    static func prepare(_ item: PhotosPickerItem, filename: String) async throws -> PhotoUpload {
        // loadTransferable cere foto ca Data. ImageIO deschide acei octeți
        // și identifică formatul. guard let verifică fiecare rezultat.
        guard let selected = try await item.loadTransferable(type: Data.self),
              let image = CGImageSourceCreateWithData(selected as CFData, nil),
              let type = CGImageSourceGetType(image) as String? else {
            throw PhotoImportError.unreadable
        }

        // Păstrăm datele JPEG și PNG și atașăm tipul MIME corespunzător.
        // Un format precum HEIC trece prin conversia în JPEG.
        let upload: PhotoUpload
        switch type {
        case UTType.jpeg.identifier:
            upload = PhotoUpload(filename: filename + ".jpg", mediaType: "image/jpeg", data: selected)
        case UTType.png.identifier:
            upload = PhotoUpload(filename: filename + ".png", mediaType: "image/png", data: selected)
        default:
            let jpeg = try compatibleJPEG(from: image)
            upload = PhotoUpload(filename: filename + ".jpg", mediaType: "image/jpeg", data: jpeg)
        }

        // Verificăm dimensiunea fișierului pregătit înainte de upload.
        // Expresia 30 × 1024 × 1024 calculează limita în octeți.
        guard upload.data.count <= 30 * 1024 * 1024 else { throw PhotoImportError.tooLarge }
        return upload
    }

    // ImageIO citește lățimea și înălțimea din metadate. ? accesează
    // o valoare opțională, iar ?? alege valoarea de rezervă dacă aceasta lipsește.
    private static func compatibleJPEG(from source: CGImageSource) throws -> Data {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        let width = properties?[kCGImagePropertyPixelWidth as String] as? Int ?? 0
        let height = properties?[kCGImagePropertyPixelHeight as String] as? Int ?? 0
        let longestSide = max(width, height)
        // Conversia limitează latura cea mai lungă la 4096 px și respectă
        // orientarea imaginii. Rezultatul este fișierul trimis serverului,
        // care generează apoi miniatura de galerie.
        let maxPixelSize = longestSide > 0 ? min(longestSide, 4096) : 4096
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        // ImageIO scrie JPEG-ul în memoria acestui buffer. La final
        // îl returnăm ca Data pentru ca PhotoAPI să îl trimită prin HTTP.
        let buffer = NSMutableData()
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let output = CGImageDestinationCreateWithData(buffer, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw PhotoImportError.unreadable
        }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(output) else { throw PhotoImportError.unreadable }
        return buffer as Data
    }
}
