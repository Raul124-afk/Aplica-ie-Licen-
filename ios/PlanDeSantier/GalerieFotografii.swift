import AVFoundation
import PhotosUI
import SwiftUI

// Ecranul principal al galeriei. Protocolul View cere proprietatea body,
// prin care descriem ce afișează SwiftUI în funcție de datele curente.
struct GalleryView: View {
    // @AppStorage salvează adresa serverului în preferințele aplicației.
    // Pe iPhone se folosește adresa Mac-ului introdusă în Setări server.
    @AppStorage("serverAddress") private var serverAddress = "http://localhost:8080"
    // @State păstrează starea ecranului. Când se schimbă lista sau o altă
    // valoare urmărită, SwiftUI actualizează elementele care o folosesc.
    // Tipul cu ? reprezintă o valoare care poate lipsi, de exemplu o eroare.
    @State private var photos: [PhotoRecord] = []
    @State private var selection: [PhotosPickerItem] = []
    @State private var selectedPhoto: PhotoRecord?
    @State private var showsSettings = false
    @State private var showsCamera = false
    @State private var loadID: UUID?
    @State private var loadError: String?
    @State private var uploadError: String?
    @State private var uploadStatus: String?

    private let accent = Color(red: 0.13, green: 0.37, blue: 0.30)
    // Proprietatea calculată construiește clientul HTTP din adresa curentă.
    // try? întoarce nil dacă adresa nu trece verificarea din PhotoAPI.
    private var api: PhotoAPI? { try? PhotoAPI(address: serverAddress) }

    var body: some View {
        NavigationStack {
            ScrollView {
                // ScrollView permite derularea. LazyVStack așază elementele vertical
                // și construiește cardurile pe măsură ce sunt necesare la afișare.
                LazyVStack(alignment: .leading, spacing: 16) {
                    takePhoto
                    addPhotos
                    galleryStatus

                    if let api {
                        // ForEach ia identificatorul fiecărei fotografii din PhotoRecord.
                        // La atingerea cardului, selectedPhoto deschide detaliul acelei poze.
                        ForEach(photos) { photo in
                            Button {
                                selectedPhoto = photo
                            } label: {
                                photoCard(photo, url: api.thumbnailURL(for: photo))
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Deschide fotografia la rezoluție completă")
                        }
                    }
                }
                .frame(maxWidth: 620)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Fotografii")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showsSettings = true
                    } label: {
                        Label("Setări server", systemImage: "gearshape")
                            .labelStyle(.iconOnly)
                    }
                    .disabled(uploadStatus != nil)
                }
            }
            // refreshable reîncarcă lista când tragem în jos. task(id:) citește
            // lista la deschiderea ecranului și pornește din nou la schimbarea adresei.
            .refreshable { await reload() }
            .task(id: serverAddress) { await reload() }
            // onChange primește fotografiile selectate. Golim selecția ca utilizatorul
            // să poată alege din nou aceleași fișiere. Task pornește încărcarea asincron.
            .onChange(of: selection) { _, items in
                guard !items.isEmpty else { return }
                selection = []
                Task { await upload(items) }
            }
            .fullScreenCover(isPresented: $showsCamera) {
                CapturaFotografie { image in
                    showsCamera = false
                    guard let image else {
                        uploadError = "Fotografia făcută cu iPhone-ul nu poate fi citită."
                        return
                    }
                    Task { await uploadCapture(image) }
                } laAnulare: {
                    showsCamera = false
                }
                .ignoresSafeArea()
            }
            // sheet afișează setările într-un ecran modal. Semnul $ oferă o legătură
            // (Binding) prin care SwiftUI poate citi și modifica starea ecranului.
            .sheet(isPresented: $showsSettings) {
                ServerSettingsView(address: serverAddress) { address in
                    guard address != serverAddress else { return }
                    photos = []
                    loadError = nil
                    uploadError = nil
                    serverAddress = address
                }
            }
            // Detaliul primește adresa fotografiei la rezoluție completă și
            // acțiunea de ștergere. Actualizăm lista după confirmarea serverului.
            .sheet(item: $selectedPhoto) { photo in
                if let api {
                    PhotoDetailView(photo: photo, url: api.originalURL(for: photo)) {
                        try await api.delete(photo)
                        // Invalidăm citirea aflată eventual în lucru. Următoarea cerere
                        // va prelua lista actualizată după eliminarea fotografiei.
                        loadID = nil
                        photos.removeAll { $0.id == photo.id }
                        Task { await reload() }
                    }
                }
            }
        }
        .tint(accent)
    }

    private var takePhoto: some View {
        Button {
            Task { await openCamera() }
        } label: {
            Label("Fă o fotografie", systemImage: "camera")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .disabled(uploadStatus != nil)
    }

    // PhotosPicker este selectorul iOS de fotografii. $selection leagă
    // selecția lui de starea ecranului și putem alege până la zece poze.
    private var addPhotos: some View {
        PhotosPicker(selection: $selection, maxSelectionCount: 10, matching: .images, preferredItemEncoding: .current) {
            Label("Adaugă fotografii", systemImage: "plus")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .disabled(uploadStatus != nil)
    }

    // @ViewBuilder combină componentele afișate condiționat,
    // precum indicatorul de încărcare, mesajele și numărul de fotografii.
    @ViewBuilder
    private var galleryStatus: some View {
        if let status = uploadStatus {
            ProgressView(status)
                .padding(.vertical, 8)
        }
        if let error = uploadError {
            Label(error, systemImage: "exclamationmark.circle")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.updatesFrequently)
        }
        if let error = loadError {
            VStack(alignment: .leading, spacing: 8) {
                Text(error)
                    .font(.subheadline)
                Button("Încearcă din nou") { Task { await reload() } }
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.background, in: RoundedRectangle(cornerRadius: 16))
        } else if photos.isEmpty {
            if loadID != nil {
                ProgressView("Se încarcă galeria")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else if uploadStatus == nil {
                ContentUnavailableView(
                    "Galeria este goală",
                    systemImage: "photo.on.rectangle",
                    description: Text("Fă o fotografie sau alege una din biblioteca iPhone-ului.")
                )
                .padding(.vertical, 16)
            }
        } else {
            Text(photos.count == 1 ? "O fotografie" : "\(photos.count) fotografii")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func photoCard(_ photo: PhotoRecord, url: URL) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                .aspectRatio(1.6, contentMode: .fit)
                .overlay {
                    // AsyncImage descarcă miniatura și ne transmite starea cererii.
                    // switch decide ce afișăm în timpul încărcării, la reușită ori la eroare.
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFit()
                                .accessibilityHidden(true)
                        case .failure:
                            Image(systemName: "photo.badge.exclamationmark")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Miniatura nu s-a încărcat")
                        default:
                            ProgressView()
                        }
                    }
                    .padding(8)
                }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(photo.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text("Miniatură \(sizeLabel(photo.thumbnailBytes)) · Original \(sizeLabel(photo.originalBytes))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(14)
        }
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }

    // @MainActor asigură actualizarea stării interfeței pe executorul
    // principal. await permite suspendarea funcției cât așteptăm serverul.
    @MainActor
    private func reload() async {
        let address = serverAddress
        // Cererea primește un identificator propriu. După răspuns, verificăm
        // că este încă cererea curentă și că utilizatorul a păstrat aceeași adresă.
        let requestID = UUID()
        loadID = requestID
        loadError = nil
        // defer execută această curățare la ieșirea din funcție,
        // inclusiv când apare o eroare sau o evaluare guard duce la return.
        defer {
            if loadID == requestID { loadID = nil }
        }
        do {
            let loaded = try await PhotoAPI(address: address).list()
            guard !Task.isCancelled, serverAddress == address, loadID == requestID else { return }
            photos = loaded
        } catch {
            guard !Task.isCancelled, serverAddress == address, loadID == requestID else { return }
            loadError = readablePhotoError(error)
        }
    }

    @MainActor
    private func openCamera() async {
        guard uploadStatus == nil else { return }
        uploadError = nil
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            uploadError = "Camera este disponibilă pe un iPhone fizic."
            return
        }
        let permission = AVCaptureDevice.authorizationStatus(for: .video)
        let allowed: Bool
        if permission == .notDetermined {
            allowed = await AVCaptureDevice.requestAccess(for: .video)
        } else {
            allowed = permission == .authorized
        }
        guard allowed else {
            uploadError = "Permite accesul la cameră din Configurări → Aplicații → Plan de Șantier → Cameră."
            return
        }
        showsCamera = true
    }

    @MainActor
    private func uploadCapture(_ image: UIImage) async {
        guard uploadStatus == nil else { return }
        guard let api else {
            uploadError = PhotoAPIError.invalidAddress.localizedDescription
            return
        }
        uploadError = nil
        uploadStatus = "Se trimite fotografia pe server"
        defer { uploadStatus = nil }

        do {
            let name = "Fotografie \(photoTimestamp())"
            // Conversia JPEG rulează în fundal. Actualizăm galeria pe MainActor.
            let photo = try await Task.detached(priority: .userInitiated) {
                try CapturaFotografie.pregateste(image, nume: name)
            }.value
            _ = try await api.upload(photo)
            await reload()
        } catch {
            uploadError = "Fotografia nu a fost încărcată. \(readablePhotoError(error))"
        }
    }

    // Încărcăm fotografiile pe rând. PhotoImport pregătește fișierul,
    // iar PhotoAPI îl trimite către Spring Boot.
    @MainActor
    private func upload(_ items: [PhotosPickerItem]) async {
        guard uploadStatus == nil else { return }
        guard let api else {
            uploadError = PhotoAPIError.invalidAddress.localizedDescription
            return
        }

        // Numele folosește data, ora și poziția fotografiei în selecție.
        let timestamp = photoTimestamp()
        var failed = 0
        var issue: String?
        uploadError = nil
        defer { uploadStatus = nil }

        // enumerated() ne dă poziția și fotografia. do/catch tratează
        // eroarea fiecărei încărcări și permite continuarea cu următoarea poză.
        for (index, item) in items.enumerated() {
            uploadStatus = "Se încarcă fotografia \(index + 1) din \(items.count)"
            do {
                let name = "Fotografie \(timestamp) - \(index + 1)"
                let image = try await PhotoImport.prepare(item, filename: name)
                _ = try await api.upload(image)
            } catch {
                failed += 1
                if issue == nil { issue = readablePhotoError(error) }
            }
        }
        if let issue {
            uploadError = "Fotografii neîncărcate: \(failed) din \(items.count). \(issue)"
        }
        if failed < items.count { await reload() }
    }

    private func photoTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return formatter.string(from: Date())
    }
}

// Setările editează o adresă temporară în address. La Salvează,
// funcția primită în onSave transmite valoarea către galerie.
private struct ServerSettingsView: View {
    // @Environment oferă acces la valorile SwiftUI din contextul curent.
    // dismiss() folosește acel context ca să închidă ecranul modal.
    @Environment(\.dismiss) private var dismiss
    @State var address: String
    let onSave: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Adresa serverului") {
                    TextField("http://Nume-Mac.local:8080", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("Pe iPhone, folosește adresa din rețeaua locală a Mac-ului. În simulator, folosește http://localhost:8080.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Setări server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anulează") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvează") {
                        onSave(address.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .disabled((try? PhotoAPI(address: address)) == nil)
                }
            }
        }
    }
}

// Ecranul de detaliu afișează fotografia la rezoluție completă
// și cere confirmare înainte de a trimite cererea de ștergere.
private struct PhotoDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDeletion = false
    @State private var isDeleting = false
    @State private var deleteError: String?
    let photo: PhotoRecord
    let url: URL
    // onDelete este o funcție primită de la galerie. Ea poate aștepta
    // răspunsul serverului (async) și poate semnala o eroare (throws).
    let onDelete: () async throws -> Void

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                VStack(spacing: 10) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFit()
                        case .failure:
                            ContentUnavailableView("Fotografia nu s-a încărcat", systemImage: "photo.badge.exclamationmark")
                        default:
                            ProgressView("Se încarcă fotografia")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Text("\(photo.title) · \(sizeLabel(photo.originalBytes))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    if let deleteError {
                        Label(deleteError, systemImage: "exclamationmark.circle")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    if isDeleting {
                        ProgressView("Se șterge fotografia")
                    } else {
                        Button(role: .destructive) {
                            confirmsDeletion = true
                        } label: {
                            Label("Șterge fotografia", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .tint(.red)
                    }
                }
                .padding()
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Fotografie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Închide") { dismiss() }
                        .disabled(isDeleting)
                }
            }
        }
        // În timpul ștergerii, ecranul rămâne deschis. Butonul din alertă
        // pornește operația după confirmarea explicită a utilizatorului.
        .interactiveDismissDisabled(isDeleting)
        .alert("Ștergi această fotografie?", isPresented: $confirmsDeletion) {
            Button("Anulează", role: .cancel) {}
            Button("Șterge", role: .destructive) { Task { await deletePhoto() } }
        } message: {
            Text("Fotografia și miniatura vor fi șterse de pe server.")
        }
    }

    // Încercăm ștergerea în do/catch. Dacă serverul confirmă, închidem
    // detaliul. În caz de eroare, afișăm mesajul în același ecran.
    @MainActor
    private func deletePhoto() async {
        isDeleting = true
        deleteError = nil
        defer { isDeleting = false }
        do {
            try await onDelete()
            dismiss()
        } catch {
            deleteError = readablePhotoError(error)
        }
    }
}

// ByteCountFormatter transformă numărul de octeți într-un text
// potrivit pentru afișare, de exemplu în KB sau MB.
private func sizeLabel(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

// Pentru o eroare de transport afișăm un mesaj despre conexiune.
// Celelalte erori folosesc descrierea lor localizată.
private func readablePhotoError(_ error: Error) -> String {
    if error is URLError {
        return "Nu se poate realiza conexiunea. Verifică dacă serverul este pornit și dacă adresa din setări este corectă."
    }
    return error.localizedDescription
}
