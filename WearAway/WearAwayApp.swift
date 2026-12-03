import SwiftData
import SwiftUI

/// WearAway — what to wear today, and what to pack for away.
@main struct WearAwayApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [ClothingItem.self, Trip.self, DislikedOutfit.self])
    }
}
