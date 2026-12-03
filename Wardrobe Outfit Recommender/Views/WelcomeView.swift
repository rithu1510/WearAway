import SwiftData
import SwiftUI

/// First-launch screen that asks for the user's name.
struct NameEntryView: View {
    @AppStorage("userName") private var userName = ""
    @State private var draftName = ""

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "hanger")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
            Text("Wardrobe")
                .font(.largeTitle.bold())
            Text("Your outfit for today, picked from the clothes you already own.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            TextField("What should we call you?", text: $draftName)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 320)
                .onSubmit(saveName)

            Button("Continue", action: saveName)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(draftName.trimmingCharacters(in: .whitespaces).isEmpty)
            Spacer()
        }
        .padding(32)
    }

    private func saveName() {
        let trimmed = draftName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        userName = trimmed
    }
}

/// Home screen: greets the user and gets them adding clothes.
struct WelcomeView: View {
    @AppStorage("userName") private var userName = ""
    @Query(sort: \ClothingItem.dateAdded, order: .reverse) private var items: [ClothingItem]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header

                    if items.isEmpty {
                        gettingStartedCard
                    } else {
                        TodayOutfitView(wardrobe: items)
                        wardrobeSummary
                    }

                    AddPhotosButton {
                        Label(items.isEmpty ? "Add / upload photos" : "Add more clothes",
                              systemImage: "photo.badge.plus")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .padding()
            }
            .navigationTitle("Home")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Welcome, \(userName) 👋")
                .font(.largeTitle.bold())
            Text(items.isEmpty
                 ? "Let's build your digital wardrobe."
                 : "Ready to plan today's outfit?")
                .font(.title3)
                .foregroundStyle(.secondary)
        }
    }

    private var gettingStartedCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Get started with your clothes")
                .font(.headline)
            step(1, "camera.fill", "Snap or upload photos of your clothes")
            step(2, "sparkles", "We suggest what each item is — type, colour, style")
            step(3, "checkmark.circle.fill", "Confirm or fix the tags and save")
            step(4, "cloud.sun.fill", "Get daily outfits for the weather and your plans")
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.tint.opacity(0.08), in: .rect(cornerRadius: 20))
    }

    private func step(_ number: Int, _ symbol: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .frame(width: 28)
                .foregroundStyle(.tint)
            Text(text)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number): \(text)")
    }

    private var wardrobeSummary: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Your wardrobe")
                    .font(.headline)
                Spacer()
                Text("\(items.count) items")
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items.prefix(10)) { item in
                        ClothingImageView(data: item.thumbnailData, placeholderSymbol: item.category.symbolName)
                            .frame(width: 90, height: 120)
                            .clipShape(.rect(cornerRadius: 12))
                            .accessibilityLabel(item.name)
                    }
                }
            }

            let missing = missingSlots
            if !missing.isEmpty {
                Label("Add some \(missing.joined(separator: ", ")) so we can build full outfits.",
                      systemImage: "lightbulb")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Outfit slots the wardrobe can't fill yet — nudges the user to add them.
    private var missingSlots: [String] {
        let present = Set(items.map(\.category.slot))
        var missing: [String] = []
        if !present.contains(.top) && !present.contains(.onePiece) { missing.append("tops") }
        if !present.contains(.bottom) && !present.contains(.onePiece) { missing.append("bottoms") }
        if !present.contains(.shoes) { missing.append("shoes") }
        return missing
    }
}

#Preview("Name entry") {
    NameEntryView()
}

#Preview("Welcome") {
    WelcomeView()
        .modelContainer(for: ClothingItem.self, inMemory: true)
}
