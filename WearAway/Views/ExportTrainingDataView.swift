import SwiftData
import SwiftUI

/// Exports tagged photos as a Create ML dataset so a better clothing classifier can be trained.
struct ExportTrainingDataView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var items: [ClothingItem]

    @State private var onlyCorrected = false
    @State private var isExporting = false
    @State private var exportURL: URL?
    @State private var errorMessage: String?

    private var correctedCount: Int { items.count(where: \.wasCorrected) }
    private var exportCount: Int { onlyCorrected ? correctedCount : items.count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Tagged photos", value: "\(items.count)")
                    LabeledContent("Corrected by you", value: "\(correctedCount)")
                } footer: {
                    Text("Corrections are where the auto-tagger guessed wrong — the most useful examples for training a better model.")
                }

                Section {
                    Toggle("Only items I corrected", isOn: $onlyCorrected)
                } footer: {
                    Text("Create ML needs examples of every category, so include everything for a first model. Export only corrections to top up an existing dataset.")
                }

                Section("What you'll get") {
                    Label("Images/<category>/ — point Create ML's Image Classifier at this folder", systemImage: "folder")
                    Label("labels.csv — tags, the original guess and confidence for each photo", systemImage: "tablecells")
                }
                .font(.subheadline)

                Section {
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Share \(exportURL.lastPathComponent)", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Button {
                            Task { await export() }
                        } label: {
                            HStack {
                                Label("Create export (\(exportCount) photos)", systemImage: "archivebox")
                                if isExporting {
                                    Spacer()
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(isExporting || exportCount == 0)
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("Export training data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            // A new choice means a new file.
            .onChange(of: onlyCorrected) { exportURL = nil }
        }
    }

    private func export() async {
        isExporting = true
        errorMessage = nil
        defer { isExporting = false }
        do {
            let rows = TrainingDataExporter.rows(from: items, onlyCorrected: onlyCorrected)
            exportURL = try await TrainingDataExporter.export(rows)
        } catch {
            errorMessage = "Couldn't create the export: \(error.localizedDescription)"
        }
    }
}
