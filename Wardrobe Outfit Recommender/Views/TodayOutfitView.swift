import SwiftData
import SwiftUI

/// Home-screen card: today's recommended outfit for the current occasion,
/// with the reasons behind it and Wear it / Shuffle actions.
struct TodayOutfitView: View {
    let wardrobe: [ClothingItem]

    @Environment(\.modelContext) private var modelContext
    @State private var occasion = Occasion.current()
    @State private var suggestions: [OutfitSuggestion] = []
    @State private var index = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Today's outfit")
                    .font(.title2.bold())
                Spacer()
                Picker("Occasion", selection: $occasion) {
                    ForEach(Occasion.allCases) { occasion in
                        Text(occasion.title).tag(occasion)
                    }
                }
                .pickerStyle(.menu)
            }

            Label(occasion.subtitle, systemImage: occasion.symbolName)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            if let outfit = currentOutfit {
                outfitContent(outfit)
            } else {
                ContentUnavailableView(
                    "Not enough clothes for \(occasion.title.lowercased()) yet",
                    systemImage: "tshirt",
                    description: Text("Add at least one top and one bottom (or a dress) that suit this occasion.")
                )
            }
        }
        .padding()
        .background(.tint.opacity(0.08), in: .rect(cornerRadius: 20))
        // Recompute only when the occasion or wardrobe size changes, so logging
        // "Wear it" doesn't immediately swap the outfit on screen.
        .task(id: "\(occasion.rawValue)-\(wardrobe.count)") {
            suggestions = OutfitRecommender.recommend(from: wardrobe, for: occasion)
            index = 0
        }
    }

    private var currentOutfit: OutfitSuggestion? {
        suggestions.isEmpty ? nil : suggestions[index % suggestions.count]
    }

    @ViewBuilder
    private func outfitContent(_ outfit: OutfitSuggestion) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(outfit.items) { item in
                    VStack(spacing: 6) {
                        ClothingImageView(data: item.thumbnailData, placeholderSymbol: item.category.symbolName)
                            .frame(width: 96, height: 124)
                            .clipShape(.rect(cornerRadius: 12))
                        HStack(spacing: 4) {
                            Circle().fill(item.color.swatch).frame(width: 8, height: 8)
                            Text(item.category.displayName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.name)
                }
            }
        }

        VStack(alignment: .leading, spacing: 6) {
            Text("Why this outfit?")
                .font(.headline)
            ForEach(outfit.reasons, id: \.self) { reason in
                Label(reason, systemImage: "checkmark.seal")
                    .font(.subheadline)
                    .labelStyle(ReasonLabelStyle())
            }
        }

        HStack {
            Button {
                wear(outfit)
            } label: {
                Label(isWornToday(outfit) ? "Wearing today" : "Wear it",
                      systemImage: isWornToday(outfit) ? "checkmark.circle.fill" : "hanger")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isWornToday(outfit))

            if suggestions.count > 1 {
                Button {
                    withAnimation { index = (index + 1) % suggestions.count }
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .controlSize(.large)

        if suggestions.count > 1 {
            Text("Option \(index % suggestions.count + 1) of \(suggestions.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    private func isWornToday(_ outfit: OutfitSuggestion) -> Bool {
        outfit.items.allSatisfy { item in
            item.lastWornDate.map { Calendar.current.isDateInToday($0) } ?? false
        }
    }

    /// Logs the outfit so tomorrow's picks avoid repeating it.
    private func wear(_ outfit: OutfitSuggestion) {
        for item in outfit.items {
            item.timesWorn += 1
            item.lastWornDate = .now
        }
        try? modelContext.save()
    }
}

/// Small icon, top-aligned with multi-line reason text.
private struct ReasonLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon
                .foregroundStyle(.tint)
            configuration.title
        }
    }
}
