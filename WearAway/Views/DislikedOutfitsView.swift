import SwiftData
import SwiftUI

/// Review and clear "Not for me" outfits, so one accidental tap doesn't hide a combo forever.
struct DislikedOutfitsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \DislikedOutfit.date, order: .reverse) private var dislikes: [DislikedOutfit]
    @Query private var wardrobe: [ClothingItem]
    @State private var isConfirmingClearAll = false

    private var itemsByID: [UUID: ClothingItem] {
        Dictionary(wardrobe.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    var body: some View {
        NavigationStack {
            List {
                if dislikes.isEmpty {
                    ContentUnavailableView(
                        "No disliked outfits",
                        systemImage: "hand.thumbsup",
                        description: Text("Outfits you mark \"Not for me\" on the Home screen appear here.")
                    )
                } else {
                    Section {
                        ForEach(dislikes) { dislike in
                            row(dislike)
                        }
                        .onDelete { offsets in
                            for index in offsets { modelContext.delete(dislikes[index]) }
                            try? modelContext.save()
                        }
                    } footer: {
                        Text("Swipe to remove one. The combination can then be suggested again, and its colour pairing is no longer held back.")
                    }
                }
            }
            .navigationTitle("Disliked outfits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                if !dislikes.isEmpty {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Clear all", role: .destructive) { isConfirmingClearAll = true }
                    }
                }
            }
            .confirmationDialog("Clear all \(dislikes.count) disliked outfits?",
                                isPresented: $isConfirmingClearAll, titleVisibility: .visible) {
                Button("Clear all", role: .destructive) {
                    for dislike in dislikes { modelContext.delete(dislike) }
                    try? modelContext.save()
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func row(_ dislike: DislikedOutfit) -> some View {
        let items = dislike.itemIDs.compactMap { itemsByID[$0] }
            .sorted { $0.category.slot == .top && $1.category.slot != .top }
        let missing = dislike.itemIDs.count - items.count
        return HStack(spacing: 12) {
            HStack(spacing: -10) {
                ForEach(items) { item in
                    ClothingImageView(data: item.thumbnailData, placeholderSymbol: item.category.symbolName)
                        .frame(width: 44, height: 54)
                        .clipShape(.rect(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.background, lineWidth: 2))
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(items.isEmpty ? "Removed items" : items.map(\.name).joined(separator: " + "))
                    .lineLimit(2)
                HStack(spacing: 6) {
                    ForEach(dislike.colorRaws, id: \.self) { raw in
                        if let color = ClothingColor(rawValue: raw) {
                            Circle().fill(color.swatch).frame(width: 9, height: 9)
                        }
                    }
                    Text(dislike.date.formatted(date: .abbreviated, time: .omitted))
                    if missing > 0 && !items.isEmpty {
                        Text("· \(missing) removed")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
