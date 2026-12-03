import PhotosUI
import SwiftData
import SwiftUI

/// One photo waiting for the user to confirm its tags before it's saved.
nonisolated struct ClothingDraft: Identifiable, Sendable {
    let id = UUID()
    let imageData: Data
    let thumbnailData: Data
    let suggestion: TagSuggestion

    var name: String
    var category: ClothingCategory
    var color: ClothingColor
    var secondaryColor: ClothingColor?
    var pattern: ClothingPattern
    var formality: Formality
    var warmth: Int

    init(imageData: Data, thumbnailData: Data, suggestion: TagSuggestion) {
        self.imageData = imageData
        self.thumbnailData = thumbnailData
        self.suggestion = suggestion
        let category = suggestion.category ?? .tshirt
        self.name = suggestion.name ?? ""
        self.category = category
        self.color = suggestion.color
        self.secondaryColor = suggestion.secondaryColor
        self.pattern = suggestion.pattern
        self.formality = suggestion.formality ?? category.defaultFormality
        self.warmth = suggestion.warmth ?? category.defaultWarmth
    }

    /// Resizes the picked photo, cuts the garment out of its background, makes a thumbnail,
    /// and runs the auto-tagger on the cut-out — all off the main actor.
    @concurrent
    static func make(from rawData: Data) async -> ClothingDraft? {
        // Downscale first: it applies the EXIF orientation and keeps Vision fast.
        guard let resized = ImageProcessor.downscaledJPEG(from: rawData, maxPixelSize: 1600) else { return nil }
        let full = await BackgroundRemover.cutOut(resized) ?? resized
        guard let thumb = ImageProcessor.downscaledJPEG(from: full, maxPixelSize: 400, quality: 0.7) else { return nil }
        let suggestion = await WardrobeTagger.suggest(for: full)
        return ClothingDraft(imageData: full, thumbnailData: thumb, suggestion: suggestion)
    }
}

/// Analyses newly picked photos, shows the suggested tags, and saves on confirm.
struct TagReviewView: View {
    let pickerItems: [PhotosPickerItem]

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var drafts: [ClothingDraft] = []
    @State private var analyzedCount = 0
    @State private var isAnalyzing = true

    var body: some View {
        NavigationStack {
            Group {
                if isAnalyzing {
                    VStack(spacing: 16) {
                        ProgressView(value: Double(analyzedCount), total: Double(max(pickerItems.count, 1)))
                            .frame(maxWidth: 240)
                        Text("Looking at your clothes… \(analyzedCount) of \(pickerItems.count)")
                            .foregroundStyle(.secondary)
                    }
                } else if drafts.isEmpty {
                    ContentUnavailableView(
                        "Couldn't read those photos",
                        systemImage: "photo.badge.exclamationmark",
                        description: Text("Try picking different images.")
                    )
                } else {
                    List {
                        Section {
                            ForEach($drafts) { $draft in
                                DraftRow(draft: $draft)
                            }
                            .onDelete { drafts.remove(atOffsets: $0) }
                        } footer: {
                            Text("Fix anything we got wrong — your corrections help the app learn your wardrobe.")
                        }
                    }
                }
            }
            .navigationTitle("Confirm tags")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save \(drafts.count)", action: save)
                        .disabled(isAnalyzing || drafts.isEmpty)
                }
            }
        }
        .task { await analyze() }
    }

    private func analyze() async {
        for item in pickerItems {
            if let data = try? await item.loadTransferable(type: Data.self),
               let draft = await ClothingDraft.make(from: data) {
                drafts.append(draft)
            }
            analyzedCount += 1
        }
        isAnalyzing = false
    }

    private func save() {
        for draft in drafts {
            let trimmed = draft.name.trimmingCharacters(in: .whitespaces)
            let item = ClothingItem(
                name: trimmed.isEmpty ? "\(draft.color.displayName) \(draft.category.displayName)" : trimmed,
                category: draft.category,
                color: draft.color,
                secondaryColor: draft.secondaryColor,
                pattern: draft.pattern,
                formality: draft.formality,
                warmth: draft.warmth,
                imageData: draft.imageData,
                thumbnailData: draft.thumbnailData,
                suggestedCategory: draft.suggestion.category,
                suggestionConfidence: draft.suggestion.confidence
            )
            modelContext.insert(item)
        }
        try? modelContext.save()
        dismiss()
    }
}

private struct DraftRow: View {
    @Binding var draft: ClothingDraft

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ClothingImageView(data: draft.thumbnailData)
                .frame(width: 84, height: 110)
                .clipShape(.rect(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 8) {
                suggestionBadge

                TextField("Name (optional)", text: $draft.name)
                    .textFieldStyle(.roundedBorder)

                Picker("Type", selection: $draft.category) {
                    ForEach(ClothingCategory.allCases) { category in
                        Label(category.displayName, systemImage: category.symbolName).tag(category)
                    }
                }
                .onChange(of: draft.category) { _, newCategory in
                    // Re-seed defaults when the type changes; the user can still tweak them.
                    draft.formality = newCategory.defaultFormality
                    draft.warmth = newCategory.defaultWarmth
                }

                Picker("Colour", selection: $draft.color) {
                    ForEach(ClothingColor.allCases) { color in
                        Text(color.displayName).tag(color)
                    }
                }

                Picker("Second colour", selection: $draft.secondaryColor) {
                    Text("None").tag(ClothingColor?.none)
                    ForEach(ClothingColor.allCases) { color in
                        Text(color.displayName).tag(ClothingColor?.some(color))
                    }
                }

                Picker("Pattern", selection: $draft.pattern) {
                    ForEach(ClothingPattern.allCases) { pattern in
                        Text(pattern.displayName).tag(pattern)
                    }
                }

                Picker("Style", selection: $draft.formality) {
                    ForEach(Formality.allCases) { formality in
                        Text(formality.displayName).tag(formality)
                    }
                }

                Stepper("Warmth: \(String(repeating: "●", count: draft.warmth))\(String(repeating: "○", count: 5 - draft.warmth))",
                        value: $draft.warmth, in: 1...5)
                    .font(.subheadline)
            }
            .pickerStyle(.menu)
        }
        .padding(.vertical, 4)
    }

    /// Tells the user who made the guess, so they know how much to trust it.
    @ViewBuilder
    private var suggestionBadge: some View {
        let suggestion = draft.suggestion
        Group {
            switch (suggestion.source, suggestion.category) {
            case (.appleIntelligence, let category?):
                Label("Apple Intelligence: \(category.displayName)", systemImage: "apple.intelligence")
                    .foregroundStyle(.tint)
            case (_, let category?):
                Label("Looks like \(category.displayName) · \(Int(suggestion.confidence * 100))%", systemImage: "sparkles")
                    .foregroundStyle(.tint)
            case (.unavailable, nil):
                Label("Auto-detect not available here — colours only. Pick a type.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            case (_, nil):
                Label("Not sure — pick a type", systemImage: "questionmark.circle")
                    .foregroundStyle(.orange)
            }
        }
        .font(.caption.weight(.semibold))
    }
}
