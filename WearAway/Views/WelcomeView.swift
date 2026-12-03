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
            Text("WearAway")
                .font(.largeTitle.bold())
            Text("What to wear today — and what to pack for away.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            TextField("What should we call you?", text: $draftName)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 320)
                .onSubmit(saveName)

            Button("Continue", action: saveName)
                .glassButton(prominent: true)
                .controlSize(.large)
                .disabled(draftName.trimmingCharacters(in: .whitespaces).isEmpty)
            Spacer()
        }
        .padding(32)
        .background(AppBackground(colors: DayPart.current().colors))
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
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ClothingItem.dateAdded, order: .reverse) private var items: [ClothingItem]

    var body: some View {
        // Re-evaluated every minute so the greeting and colours follow the time of day.
        TimelineView(.everyMinute) { context in
            let dayPart = DayPart.current(at: context.date)
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        header(dayPart)

                        if items.isEmpty {
                            gettingStartedCard
                        } else {
                            laundryBanner
                            TodayOutfitView(wardrobe: items)
                            tipBanner
                            wardrobeSummary
                        }

                        AddPhotosButton {
                            Label(items.isEmpty ? "Add / upload photos" : "Add more clothes",
                                  systemImage: "photo.badge.plus")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .glassButton(prominent: true)
                        .controlSize(.large)
                    }
                    .padding()
                }
                .background(AppBackground(colors: dayPart.colors))
            }
        }
    }

    /// Hero banner that changes with the time of day.
    private func header(_ dayPart: DayPart) -> some View {
        GradientBanner(
            colors: dayPart.colors,
            symbolName: dayPart.symbolName,
            title: userName.isEmpty ? dayPart.greeting : "\(dayPart.greeting), \(userName)",
            subtitle: items.isEmpty
                ? "Let's build your digital wardrobe."
                : "\(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide))) · Ready to plan today's outfit?"
        )
    }

    // MARK: - Reminder banners

    @ViewBuilder
    private var laundryBanner: some View {
        let inLaundry = items.filter(\.isInLaundry)
        if !inLaundry.isEmpty {
            InfoBanner(
                symbolName: "washer.fill",
                tint: .blue,
                title: inLaundry.count == 1 ? "1 item in the laundry" : "\(inLaundry.count) items in the laundry",
                message: "They won't show up in outfits until they're back in your wardrobe.",
                actionTitle: "Everything's back",
                action: {
                    withAnimation {
                        for item in inLaundry { item.isInLaundry = false }
                    }
                    try? modelContext.save()
                }
            )
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var tipBanner: some View {
        if let tip = wardrobeTip {
            InfoBanner(symbolName: tip.symbol, tint: .yellow, title: "Wardrobe tip", message: tip.message)
        }
    }

    /// One helpful nudge at a time: first anything blocking more outfits, then rotation reminders.
    private var wardrobeTip: (symbol: String, message: String)? {
        let available = items.filter { !$0.isInLaundry }
        let tops = available.count { $0.category.slot == .top }
        let bottoms = available.count { $0.category.slot == .bottom }
        let dresses = available.count { $0.category.slot == .onePiece }

        if tops == 0 && dresses == 0 {
            return ("tshirt", "Add a top or a dress so we can start building outfits.")
        }
        if bottoms == 0 && dresses == 0 {
            return ("hanger", "Add a pair of pants or a skirt so we can start building outfits.")
        }
        if tops * bottoms + dresses < 2 {
            return ("plus.circle", tops <= bottoms
                    ? "Add another top to unlock more outfit options."
                    : "Add a 2nd pair of pants to unlock more outfit options.")
        }

        let now = Date.now
        let forgotten = available
            .compactMap { item in item.lastWornDate.map { (item, now.timeIntervalSince($0) / 86_400) } }
            .filter { $0.1 >= 14 }
            .max { $0.1 < $1.1 }
        if let (item, days) = forgotten {
            return ("clock.arrow.circlepath",
                    "You haven't worn your \(item.name.lowercased()) in \(Int(days) / 7) weeks — give it an outing?")
        }
        if let unworn = available.first(where: { $0.timesWorn == 0 && now.timeIntervalSince($0.dateAdded) > 7 * 86_400 }) {
            return ("sparkles", "Your \(unworn.name.lowercased()) hasn't been worn yet. Maybe today?")
        }
        return nil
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
        .glassCard()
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
                let inLaundry = items.count(where: \.isInLaundry)
                Text(inLaundry > 0 ? "\(items.count) items · \(inLaundry) in laundry" : "\(items.count) items")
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
        }
        .padding()
        .glassCard()
    }
}

#Preview("Name entry") {
    NameEntryView()
}

#Preview("Welcome") {
    WelcomeView()
        .modelContainer(for: [ClothingItem.self, DislikedOutfit.self], inMemory: true)
}

#Preview("Welcome – with clothes") {
    let container = try! ModelContainer(for: ClothingItem.self, DislikedOutfit.self,
                                        configurations: .init(isStoredInMemoryOnly: true))
    let samples: [(String, ClothingCategory, ClothingColor, Bool)] = [
        ("White shirt", .shirt, .white, false),
        ("Blue tee", .tshirt, .blue, false),
        ("Navy chinos", .trousers, .navy, false),
        ("Jeans", .jeans, .blue, false),
        ("Black hoodie", .hoodie, .black, true)
    ]
    for (name, category, color, inLaundry) in samples {
        let item = ClothingItem(name: name, category: category, color: color, secondaryColor: nil, pattern: .solid,
                                formality: category.defaultFormality, warmth: category.defaultWarmth,
                                imageData: Data(), thumbnailData: Data(), suggestedCategory: nil, suggestionConfidence: 0)
        item.isInLaundry = inLaundry
        container.mainContext.insert(item)
    }
    return WelcomeView()
        .modelContainer(container)
}
