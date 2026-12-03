import Foundation

/// Packages confirmed wardrobe photos as a Create ML image-classifier dataset:
///
///     WearAwayTrainingData/
///       Images/<category>/<item-id>.jpg   ← point Create ML at this folder
///       labels.csv                         ← every tag, plus what the tagger guessed
///
/// Items where the user corrected the auto-tag are the most valuable rows — they're
/// exactly the cases the current model gets wrong. The result is zipped for the share sheet.
nonisolated enum TrainingDataExporter {

    struct Row: Sendable {
        let id: UUID
        let label: String
        let suggestedLabel: String?
        let confidence: Double
        let color: String
        let pattern: String
        let formality: Int
        let warmth: Int
        let wasCorrected: Bool
        let imageData: Data
    }

    @MainActor
    static func rows(from items: [ClothingItem], onlyCorrected: Bool) -> [Row] {
        items
            .filter { !onlyCorrected || $0.wasCorrected }
            .map { item in
                Row(id: item.id, label: item.category.rawValue, suggestedLabel: item.suggestedCategoryRaw,
                    confidence: item.suggestionConfidence, color: item.color.rawValue,
                    pattern: item.pattern.rawValue, formality: item.formality.rawValue,
                    warmth: item.warmth, wasCorrected: item.wasCorrected, imageData: item.imageData)
            }
    }

    /// Writes the dataset and returns the URL of a .zip ready to share.
    @concurrent
    static func export(_ rows: [Row]) async throws -> URL {
        let fileManager = FileManager.default
        let stamp = Date.now.formatted(.iso8601.year().month().day())
        let workDir = fileManager.temporaryDirectory.appending(path: "export-\(UUID().uuidString)")
        let root = workDir.appending(path: "WearAwayTrainingData-\(stamp)")
        let images = root.appending(path: "Images")
        try fileManager.createDirectory(at: images, withIntermediateDirectories: true)

        var csv = "id,label,suggested_label,confidence,was_corrected,color,pattern,formality,warmth,file\n"
        for row in rows where !row.imageData.isEmpty {
            let folder = images.appending(path: row.label)
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            let fileName = "\(row.id.uuidString).jpg"
            try row.imageData.write(to: folder.appending(path: fileName))
            csv += [
                row.id.uuidString, row.label, row.suggestedLabel ?? "",
                String(format: "%.3f", row.confidence), row.wasCorrected ? "1" : "0",
                row.color, row.pattern, String(row.formality), String(row.warmth),
                "Images/\(row.label)/\(fileName)"
            ].joined(separator: ",") + "\n"
        }
        try csv.write(to: root.appending(path: "labels.csv"), atomically: true, encoding: .utf8)

        return try zip(root, into: workDir)
    }

    /// Zips a folder using the system's built-in archiving for uploads.
    private static func zip(_ folder: URL, into directory: URL) throws -> URL {
        var coordinatorError: NSError?
        var zipURL: URL?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordinatorError) { tempZip in
            // The temporary zip only exists inside this block, so move it somewhere stable.
            let destination = directory.appending(path: folder.lastPathComponent + ".zip")
            do {
                try FileManager.default.copyItem(at: tempZip, to: destination)
                zipURL = destination
            } catch {
                copyError = error
            }
        }
        if let coordinatorError { throw coordinatorError }
        if let copyError { throw copyError }
        guard let zipURL else { throw CocoaError(.fileWriteUnknown) }
        return zipURL
    }
}
