import SwiftData
import SwiftUI

/// Where an item currently is. Only items in the wardrobe are used for outfits.
private enum Availability: CaseIterable, Identifiable {
    case all, wardrobe, laundry

    var id: Self { self }

    var title: String {
        switch self {
        case .all: "All"
        case .wardrobe: "In wardrobe"
        case .laundry: "In laundry"
        }
    }

    func includes(_ item: ClothingItem) -> Bool {
        switch self {
        case .all: true
        case .wardrobe: !item.isInLaundry
        case .laundry: item.isInLaundry
        }
    }
}

/// Grid of every saved item, filterable by outfit slot and by wardrobe / laundry.
struct WardrobeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ClothingItem.dateAdded, order: .reverse) private var items: [ClothingItem]
    @State private var filter: OutfitSlot?
    @State private var availability = Availability.all

    // Multi-select delete mode.
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var pendingDeletion: [ClothingItem] = []
    @State private var isExportingTrainingData = false
    @State private var isReviewingDislikes = false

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
                        availabilityPicker
                        filterBar
                        if availability == .laundry && !filteredItems.isEmpty && !isSelecting {
                            Button("Everything's back from the laundry", systemImage: "hanger") {
                                setInLaundry(false, for: filteredItems)
                            }
                            .buttonStyle(.bordered)
                            .padding(.bottom, 8)
                        }
                        if filteredItems.isEmpty {
                            ContentUnavailableView(
                                availability == .laundry ? "Nothing in the laundry" : "No clothes here",
                                systemImage: availability == .laundry ? "washer" : "hanger",
                                description: Text(availability == .laundry
                                                  ? "Everything is in your wardrobe and ready to wear."
                                                  : "Try a different filter.")
                            )
                        }
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(filteredItems) { item in
                                gridCell(for: item)
                            }
                        }
                        .padding(.horizontal)
                    }
                }
            }
            .background(AppBackground(colors: DayPart.current().colors))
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
                    if !items.isEmpty {
                        ToolbarItem(placement: .secondaryAction) {
                            Button("Disliked outfits", systemImage: "hand.thumbsdown") {
                                isReviewingDislikes = true
                            }
                        }
                        ToolbarItem(placement: .secondaryAction) {
                            Button("Export training data", systemImage: "square.and.arrow.up.on.square") {
                                isExportingTrainingData = true
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $isExportingTrainingData) {
                ExportTrainingDataView()
            }
            .sheet(isPresented: $isReviewingDislikes) {
                DislikedOutfitsView()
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
                Button(item.isInLaundry ? "Back in wardrobe" : "Send to laundry",
                       systemImage: item.isInLaundry ? "hanger" : "washer") {
                    setInLaundry(!item.isInLaundry, for: [item])
                }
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
            Menu {
                Button("Back in wardrobe", systemImage: "hanger") {
                    moveSelection(toLaundry: false)
                }
                Button("Send to laundry", systemImage: "washer") {
                    moveSelection(toLaundry: true)
                }
            } label: {
                Label("Move", systemImage: "arrow.left.arrow.right")
            }
            .buttonStyle(.bordered)
            .disabled(selectedIDs.isEmpty)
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

    // MARK: - Laundry

    private func setInLaundry(_ inLaundry: Bool, for targets: [ClothingItem]) {
        withAnimation {
            for item in targets {
                item.isInLaundry = inLaundry
            }
        }
        try? modelContext.save()
    }

    private func moveSelection(toLaundry: Bool) {
        setInLaundry(toLaundry, for: items.filter { selectedIDs.contains($0.id) })
        selectedIDs.removeAll()
        isSelecting = false
    }

    // MARK: - Filters

    private var filteredItems: [ClothingItem] {
        items.filter { item in
            availability.includes(item) && (filter == nil || item.category.slot == filter)
        }
    }

    private var laundryCount: Int {
        items.count(where: \.isInLaundry)
    }

    private var availabilityPicker: some View {
        Picker("Show", selection: $availability) {
            ForEach(Availability.allCases) { option in
                if option == .laundry && laundryCount > 0 {
                    Text("\(option.title) (\(laundryCount))").tag(option)
                } else {
                    Text(option.title).tag(option)
                }
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.top, 8)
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
                chip("Sleepwear", isSelected: filter == .sleepwear) { filter = .sleepwear }
                chip("Accessories", isSelected: filter == .accessory) { filter = .accessory }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 8)
    }

    private func chip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .glassButton(prominent: isSelected)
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
                // Dim items in the wash so it's clear they won't be suggested.
                .opacity(item.isInLaundry ? 0.45 : 1)
                .overlay(alignment: .topTrailing) {
                    if item.isFavorite {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.pink)
                            .padding(6)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if item.isInLaundry {
                        Label("Laundry", systemImage: "washer")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.thinMaterial, in: .capsule)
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

/// Pending edits to an item's tags. Nothing touches the saved item until the user confirms,
/// because tags drive every outfit suggestion.
struct ClothingTagDraft: Equatable {
    var name: String
    var category: ClothingCategory
    var color: ClothingColor
    var secondaryColor: ClothingColor?
    var pattern: ClothingPattern
    var formality: Formality
    var warmth: Int

    init(_ item: ClothingItem) {
        name = item.name
        category = item.category
        color = item.color
        secondaryColor = item.secondaryColor
        pattern = item.pattern
        formality = item.formality
        warmth = item.warmth
    }

    func apply(to item: ClothingItem) {
        item.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        item.category = category
        item.color = color
        item.secondaryColor = secondaryColor
        item.pattern = pattern
        item.formality = formality
        item.warmth = warmth
    }

    /// Human-readable "before → after" lines for the confirmation dialog.
    func changes(from original: ClothingTagDraft) -> [String] {
        var lines: [String] = []
        func note(_ label: String, _ old: String, _ new: String) {
            if old != new { lines.append("\(label): \(old) → \(new)") }
        }
        note("Name", original.name, name)
        note("Type", original.category.displayName, category.displayName)
        note("Colour", original.color.displayName, color.displayName)
        note("Second colour", original.secondaryColor?.displayName ?? "None", secondaryColor?.displayName ?? "None")
        note("Pattern", original.pattern.displayName, pattern.displayName)
        note("Style", original.formality.displayName, formality.displayName)
        note("Warmth", "\(original.warmth)/5", "\(warmth)/5")
        return lines
    }
}

/// Full photo plus editable tags for a saved item. Tag edits are held as a draft and only
/// saved after the user confirms; availability and favourite are quick toggles that apply at once.
struct ClothingDetailView: View {
    @Bindable var item: ClothingItem

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingDelete = false
    @State private var original: ClothingTagDraft
    @State private var draft: ClothingTagDraft
    @State private var isConfirmingSave = false

    init(item: ClothingItem) {
        self.item = item
        let tags = ClothingTagDraft(item)
        _original = State(initialValue: tags)
        _draft = State(initialValue: tags)
    }

    private var hasChanges: Bool { draft != original }
    private var canSave: Bool { hasChanges && !draft.name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        Form {
            Section {
                ClothingImageView(data: item.imageData, placeholderSymbol: item.category.symbolName)
                    .frame(maxWidth: .infinity)
                    .frame(height: 320)
                    .clipShape(.rect(cornerRadius: 12))
            }
            Section {
                Picker("Where is it?", selection: $item.isInLaundry) {
                    Label("In wardrobe", systemImage: "hanger").tag(false)
                    Label("In laundry", systemImage: "washer").tag(true)
                }
                .pickerStyle(.segmented)
                Toggle("Favorite", isOn: $item.isFavorite)
            } header: {
                Text("Availability")
            } footer: {
                Text(item.isInLaundry
                     ? "Won't be suggested in outfits until it's back in your wardrobe."
                     : "Ready to wear — can be suggested in outfits.")
            }
            Section {
                TextField("Name", text: $draft.name)
                Picker("Type", selection: $draft.category) {
                    ForEach(ClothingCategory.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Colour", selection: $draft.color) {
                    ForEach(ClothingColor.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Second colour", selection: $draft.secondaryColor) {
                    Text("None").tag(ClothingColor?.none)
                    ForEach(ClothingColor.allCases) { Text($0.displayName).tag(ClothingColor?.some($0)) }
                }
                Picker("Pattern", selection: $draft.pattern) {
                    ForEach(ClothingPattern.allCases) { Text($0.displayName).tag($0) }
                }
                Picker("Style", selection: $draft.formality) {
                    ForEach(Formality.allCases) { Text($0.displayName).tag($0) }
                }
                Stepper("Warmth: \(draft.warmth) / 5", value: $draft.warmth, in: 1...5)
            } header: {
                Text("Tags")
            } footer: {
                Text(hasChanges
                     ? "Unsaved changes — tap Save to update this item and your outfit suggestions."
                     : "Spotted a wrong tag? Change it here, then tap Save.")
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
        // With unsaved edits, leaving goes through Cancel (discard) or Save (confirm) instead of Back.
        .navigationBarBackButtonHidden(hasChanges)
        .toolbar {
            if hasChanges {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        withAnimation { draft = original }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { isConfirmingSave = true }
                        .disabled(!canSave)
                }
            }
        }
        .alert("Save these changes?", isPresented: $isConfirmingSave) {
            Button("Yes, save") { save() }
            Button("No", role: .cancel) {}
        } message: {
            Text((draft.changes(from: original) + ["", "Your outfit suggestions will update to match."])
                .joined(separator: "\n"))
        }
    }

    private func save() {
        draft.apply(to: item)
        try? modelContext.save()
        original = ClothingTagDraft(item)
        draft = original
    }
}

#Preview {
    WardrobeView()
        .modelContainer(for: ClothingItem.self, inMemory: true)
}
