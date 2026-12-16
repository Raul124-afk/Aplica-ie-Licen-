// SwiftUI oferă tipurile cu care construim ecranele aplicației.
import SwiftUI

// @main marchează punctul de pornire. iOS pornește aplicația de la acest tip,
// care respectă protocolul App din SwiftUI.
@main
struct PlanDeSantierApp: App {
    // Scena descrie fereastra aplicației. Conținutul WindowGroup este
    // GalleryView, adică primul ecran pe care îl vede utilizatorul.
    var body: some Scene {
        WindowGroup {
            GalleryView()
        }
    }
}
