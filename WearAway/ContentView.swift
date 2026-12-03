import SwiftData
import SwiftUI

struct ContentView: View {
    @AppStorage("userName") private var userName = ""

    var body: some View {
        if userName.isEmpty {
            NameEntryView()
        } else {
            TabView {
                Tab("Home", systemImage: "house") {
                    WelcomeView()
                }
                Tab("Wardrobe", systemImage: "hanger") {
                    WardrobeView()
                }
                Tab("Trips", systemImage: "suitcase.fill") {
                    TripsView()
                }
            }
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [ClothingItem.self, Trip.self, DislikedOutfit.self], inMemory: true)
}
