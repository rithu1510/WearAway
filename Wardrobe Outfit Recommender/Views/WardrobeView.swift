import SwiftData
import SwiftUI

/// Grid of every saved item, filterable by outfit slot.
struct WardrobeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ClothingItem.dateAdded, order: .reverse) private var items: [ClothingItem]
    @State private var filter: OutfitSlot?

    // Multi-select delete mode.
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var pendingDeletion: [ClothingItem] = []

    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 12)]

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty {
                    ContentUnavailableView {
                        Label("No clothes yet", systemImage: "hanger")
                    } description: {
                        Text("Upload photos and we'll tag them for you.")
                    } actions: {
                        AddPhotosButton { Text("Add photos") }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    ScrollView {
                        filterBar
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(filteredItems) { item in
                                gridCell(for: item)
                            }
                        }
                        .padding(.horizontal)
                    }
                }
            }
            .navigationTitle(isSelecting ? selectionTitle : "Wardrobe")
            .navigationDestination(for: ClothingItem.self) { item in
                ClothingDetailView(item: item)
            }
            .toolbar {
                if !items.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(isSelecting ? "Done" : "Select") {
                            isSelecting.toggle()
                            selectedIDs.removeAll()
                        }
                    }
                }
                if !isSelecting {
                    ToolbarItem(placement: .primaryAction) {
                        AddPhotosButton {
                            Label("Add clothes", systemImage: "plus")
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if isSelecting {
                    selectionBar
                }
            }
            .confirmationDialog(
                deletionTitle,
                isPresented: Binding(
                    get: { !pendingDeletion.isEmpty },
                    set: { if !$0 { pendingDeletion = [] } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive, action: deletePending)
                Button("Cancel", role: .cancel) { pendingDeletion = [] }
            } message: {
                Text("The photos and tags will be removed from your wardrobe. This can't be undone.")
            }
        }
    }

    // MARK: - Grid cells

    @ViewBuilder
    private func gridCell(for item: ClothingItem) -> some View {
        if isSelecting {
            // In select mode a tap toggles the checkmark instead of opening details.
            Button {
                toggleSelection(item)
            } label: {
                ClothingCell(item: item)
                    .overlay(alignment: .topLeading) {
                        Image(systemName: selectedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, selectedIDs.contains(item.id) ? Color.accentColor : .black.opacity(0.3))
                            .padding(6)
                    }
                    .opacity(selectedIDs.contains(item.id) ? 0.75 : 1)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selectedIDs.contains(item.id) ? .isSelected : [])
        } else {
            NavigationLink(value: item) {
                ClothingCell(item: item)
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button(item.isFavorite ? "Unfavorite" : "Favorite",
                       systemImage: item.isFavorite ? "heart.slash" : "heart") {
                    item.isFavorite.toggle()
                }
                Button("Delete", systemImage: "trash", role: .destructive) {
                    pendingDeletion = [item]
                }
            }
        }
    }

    // MARK: - Selection & deletion

    private var selectionTitle: String {
        selectedIDs.isEmpty ? "Select items" : "\(selectedIDs.count) selected"
    }

    private var deletionTitle: String {
        pendingDeletion.count == 1
            ? "Delete \"\(pendingDeletion[0].name)\"?"
            : "Delete \(pendingDeletion.count) items?"
    }

    private var selectionBar: some View {
        let allVisibleSelected = !filteredItems.isEmpty
            && filteredItems.allSatisfy { selectedIDs.contains($0.id) }

        return HStack {
            Button(allVisibleSelected ? "Deselect All" : "Select All") {
                if allVisibleSelected {
                    selectedIDs.subtract(filteredItems.map(\.id))
                } else {
                    selectedIDs.formUnion(filteredItems.map(\.id))
                }
            }
            Spacer()
            Button("Delete (\(selectedIDs.count))", systemImage: "trash", role: .destructive) {
                pendingDeletion = items.filter { selectedIDs.contains($0.id) }
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(selectedIDs.isEmpty)
        }
        .padding()
        .background(.bar)
    }

    private func toggleSelection(_ item: ClothingItem) {
        if selectedIDs.contains(item.id) {
            selectedIDs.remove(item.id)
        } else {
            selectedIDs.insert(item.id)
        }
    }

    private func deletePending() {
        for item in pendingDeletion {
            modelContext.delete(item)
        }
        try? modelContext.save()
        pendingDeletion = []
        selectedIDs.removeAll()
        isSelecting = false
    }

    private var filteredItems: [ClothingItem] {
        guard let filter else { return items }
        return items.filter { $0.category.slot == filter }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                chip("All", isSelected: filter == nil) { filter = nil }
                chip("Tops", isSelected: filter == .top) { filter = .top }
                chip("Bottoms", isSelected: filter == .bottom) { filter = .bottom }
                chip("Dresses", isSelected: filter == .onePiece) { filter = .onePiece }
                chip("Layers", isSelected: filter == .outerwear) { filter = .outerwear }
                chip("Shoes", isSelected: filter == .shoes) { filter = .shoes }
                chip("Accessories", isSelected: filter == .accessory) { filter = .accessory }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 8)
    }

    private func chip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .tint(isSelected ? .accentColor : .secondary)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ClothingCell: View {
    let item: ClothingItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ClothingImageView(data: item.thumbnailData, placeholderSymbol: item.category.symbolName)
                .frame(height: 140)
                .frame(maxWidth: .infinity)
                .clipShape(.rect(cornerRadius: 12))
                .overlay(alignment: .topTrailing) {
                    if item.isFavorite {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.pink)
                            .padding(6)
                    }
                }
            HStack(spacing: 6) {
                Circle()
                    .fill(item.color.swatch)
                    .stroke(.secondary.opacity(0.4), lineWidth: 0.5)
                    .frame(width: 10, height: 10)
                Text(item.name)
                    .font(.caption)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Full photo plus editable tags for a saved item.
struct ClothingDetailView: View {
    @Bindable var item: ClothingItem

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingDelete = false

    var body: some View {
        Form {
            Section {
                ClothingImageView(data: item.imageData, placeholderSymbol: item.category.symbolName)
                    .frame(maxWidth: .infinity)
                    .frame(height: 320)
                    .clipShape(.rect(cornerRadius: 12))
            }
            Section("Tags") {
                TextField("Name", text: $item.name)
                Picker("Type", selection: Binding(get: { item.category }, set: { item.category = $0 })) {
                    ForEach(ClothingCategory.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Colour", selection: Binding(get: { item.color }, set: { item.color = $0 })) {
                    ForEach(ClothingColor.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Second colour", selection: Binding(get: { item.secondaryColor }, set: { item.secondaryColor = $0 })) {
                    Text("None").tag(ClothingColor?.none)
                    ForEach(ClothingColor.allCases) { Text($0.displayName).tag(ClothingColor?.some($0)) }
                }
                Picker("Pattern", selection: Binding(get: { item.pattern }, set: { item.pattern = $0 })) {
                    ForEach(ClothingPattern.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Style", selection: Binding(get: { item.formality }, set: { item.formality = $0 })) {
                    ForEach(Formality.allCases) { Text($0.displayName).tag($0) }
                }
                Stepper("Warmth: \(item.warmth) / 5", value: $item.warmth, in: 1...5)
                Toggle("Favorite", isOn: $item.isFavorite)
            }
            Section("History") {
                LabeledContent("Times worn", value: "\(item.timesWorn)")
                LabeledContent("Last worn", value: item.lastWornDate?.formatted(date: .abbreviated, time: .omitted) ?? "Never")
                LabeledContent("Added", value: item.dateAdded.formatted(date: .abbreviated, time: .omitted))
            }
            Section {
                Button("Remove from wardrobe", systemImage: "trash", role: .destructive) {
                    isConfirmingDelete = true
                }
            } footer: {
                Text("Not wearing this anymore? Removing it means it won't be suggested in outfits.")
            }
        }
        .navigationTitle(item.name)
        .confirmationDialog("Delete \"\(item.name)\"?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                // Leave the screen first so nothing renders the deleted item.
                dismiss()
                modelContext.delete(item)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The photo and tags will be removed. This can't be undone.")
        }
    }
}

#Preview {
    WardrobeView()
        .modelContainer(for: ClothingItem.self, inMemory: true)
}
