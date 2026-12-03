import PhotosUI
import SwiftUI

/// A batch of picked photos, wrapped so it can drive `.sheet(item:)`.
private struct ImportBatch: Identifiable {
    let id = UUID()
    let items: [PhotosPickerItem]
}

/// Photo picker that opens the tag-review sheet for whatever the user selects.
struct AddPhotosButton<Label: View>: View {
    @ViewBuilder var label: () -> Label

    @State private var selection: [PhotosPickerItem] = []
    @State private var batch: ImportBatch?

    var body: some View {
        PhotosPicker(selection: $selection, maxSelectionCount: 20, matching: .images) {
            label()
        }
        .onChange(of: selection) { _, newValue in
            guard !newValue.isEmpty else { return }
            batch = ImportBatch(items: newValue)
            selection = []
        }
        .sheet(item: $batch) { batch in
            TagReviewView(pickerItems: batch.items)
        }
    }
}
