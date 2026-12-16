import Foundation

// Reprezintă metadatele unei fotografii primite de la server.
// Decodable permite conversia din JSON, iar Identifiable folosește id
// pentru ca SwiftUI să recunoască fotografia în listă.
struct PhotoRecord: Decodable, Identifiable {
    let id: UUID
    let filename: String
    let originalBytes: Int64
    let thumbnailBytes: Int64

    // Proprietate calculată. Obținem titlul pentru afișare din numele
    // fișierului, prin eliminarea extensiei.
    var title: String { (filename as NSString).deletingPathExtension }
}

// Datele unei fotografii pregătite pentru trimitere. Data conține
// octeții fișierului, iar mediaType declară formatul, de exemplu image/jpeg.
struct PhotoUpload {
    let filename: String
    let mediaType: String
    let data: Data
}

// Un enum definește cazurile de eroare. rejected(String) asociază
// un mesaj cazului respectiv, iar LocalizedError îl face disponibil interfeței.
enum PhotoAPIError: LocalizedError {
    case invalidAddress
    case invalidResponse
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .invalidAddress:
            return "Introdu o adresă ca http://localhost:8080."
        case .invalidResponse:
            return "Răspunsul serverului nu poate fi citit."
        case .rejected(let message):
            return message
        }
    }
}

// Clientul HTTP al aplicației. Aici se construiesc cererile către
// Spring Boot pentru listare, încărcare și ștergere.
struct PhotoAPI {
    private struct Problem: Decodable { let detail: String? }

    private let endpoint: URL

    // URLComponents descompune adresa în părți. guard let extrage
    // valorile necesare, iar throws permite transmiterea unei erori pentru o adresă invalidă.
    init(address: String) throws {
        guard let components = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.path.isEmpty || components.path == "/",
              let root = components.url else {
            throw PhotoAPIError.invalidAddress
        }
        endpoint = root.appendingPathComponent("api").appendingPathComponent("photos")
    }

    // URLSession face cererea GET. Așteptăm răspunsul cu await,
    // apoi decodăm lista JSON într-un tablou de PhotoRecord.
    func list() async throws -> [PhotoRecord] {
        let (data, response) = try await URLSession.shared.data(from: endpoint)
        return try decode([PhotoRecord].self, from: data, response: response)
    }

    // Cererea POST trimite fotografia în câmpul file, în format
    // multipart/form-data. Separatoarele boundary marchează începutul
    // și sfârșitul câmpului cu date binare.
    func upload(_ photo: PhotoUpload) async throws -> PhotoRecord {
        let boundary = UUID().uuidString
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let headers = [
            "--\(boundary)",
            "Content-Disposition: form-data; name=\"file\"; filename=\"\(photo.filename)\"",
            "Content-Type: \(photo.mediaType)", "", ""
        ].joined(separator: "\r\n")
        // Antetul porțiunii este text UTF-8. Îi adăugăm direct octeții
        // fotografiei și separatorul final pentru a forma corpul cererii.
        var body = Data(headers.utf8)
        body.append(photo.data)
        body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)
        let (data, response) = try await URLSession.shared.upload(for: request, from: body)
        return try decode(PhotoRecord.self, from: data, response: response)
    }

    // DELETE indică fotografia prin UUID. După succes, eliminăm
    // răspunsurile păstrate local pentru original și miniatură.
    func delete(_ photo: PhotoRecord) async throws {
        var request = URLRequest(url: photoURL(for: photo))
        request.httpMethod = "DELETE"
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response, data: data)

        URLCache.shared.removeCachedResponse(for: URLRequest(url: thumbnailURL(for: photo)))
        URLCache.shared.removeCachedResponse(for: URLRequest(url: originalURL(for: photo)))
    }

    // Serverul oferă două adrese pentru același ID. Galeria cere
    // miniatura, iar detaliul cere fișierul la rezoluție completă.
    func thumbnailURL(for photo: PhotoRecord) -> URL {
        photoURL(for: photo).appendingPathComponent("thumbnail")
    }

    func originalURL(for photo: PhotoRecord) -> URL {
        photoURL(for: photo).appendingPathComponent("original")
    }

    private func photoURL(for photo: PhotoRecord) -> URL {
        endpoint.appendingPathComponent(photo.id.uuidString.lowercased())
    }

    // T este un tip generic. Același cod de decodare poate întoarce
    // o înregistrare ori o listă, dacă tipul respectă Decodable.
    private func decode<T: Decodable>(_ type: T.Type, from data: Data, response: URLResponse) throws -> T {
        try validate(response, data: data)
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw PhotoAPIError.invalidResponse
        }
    }

    // Verificăm dacă răspunsul este HTTP și dacă are un cod 2xx.
    // La eroare folosim mesajul serverului, când acesta apare în JSON.
    private func validate(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw PhotoAPIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let problem = try? JSONDecoder().decode(Problem.self, from: data)
            throw PhotoAPIError.rejected(problem?.detail ?? "Eroare de la server (\(http.statusCode)).")
        }
    }
}
