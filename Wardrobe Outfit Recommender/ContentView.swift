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
            }
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: ClothingItem.self, inMemory: true)
}
