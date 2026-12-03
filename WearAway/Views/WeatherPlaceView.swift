import SwiftUI

/// Chooses where Today's weather comes from: here, a destination for today, and a saved
/// home city that's used whenever location is off.
struct WeatherPlaceView: View {
    @Binding var destination: Place?

    @Environment(\.dismiss) private var dismiss
    @AppStorage("homeCity") private var homeCityData: Data?

    private enum Purpose: String, CaseIterable, Identifiable {
        case destination, home
        var id: Self { self }
        var title: String { self == .destination ? "Today's destination" : "Home city" }
    }

    @State private var purpose = Purpose.destination
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var isSearching = false
    @State private var searchFailed = false

    private var home: Place? { Place(encoded: homeCityData) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Dress for the weather in") {
                    choiceRow("Where I am", detail: "Current location", systemImage: "location.fill",
                              isSelected: destination == nil) {
                        destination = nil
                        dismiss()
                    }
                    if let destination {
                        choiceRow(destination.displayName, detail: "Today's destination", systemImage: "mappin",
                                  isSelected: true) {}
                    }
                }

                Section {
                    if let home {
                        LabeledContent("Home city", value: home.displayName)
                        Button("Remove home city", role: .destructive) { homeCityData = nil }
                    } else {
                        Text("Not set")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Home city")
                } footer: {
                    Text("Used whenever location is off or unavailable, so outfits still match the weather.")
                }

                Section("Find a city") {
                    Picker("Use it as", selection: $purpose) {
                        ForEach(Purpose.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    TextField("City name, e.g. Chicago", text: $query)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.words)

                    if isSearching {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else if searchFailed {
                        Label("Couldn't search right now. Check your connection.", systemImage: "wifi.exclamationmark")
                            .foregroundStyle(.secondary)
                    } else if results.isEmpty && query.trimmingCharacters(in: .whitespaces).count >= 2 {
                        Text("No matching cities")
                            .foregroundStyle(.secondary)
                    }

                    ForEach(results) { place in
                        Button {
                            choose(place)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.displayName)
                                    .foregroundStyle(.primary)
                                if let country = place.country {
                                    Text(country)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Weather location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            // Search as the user types, after a short pause.
            .task(id: query) {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                await search()
            }
        }
    }

    private func choiceRow(_ title: String, detail: String, systemImage: String, isSelected: Bool,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).foregroundStyle(.primary)
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: systemImage)
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func search() async {
        searchFailed = false
        guard query.trimmingCharacters(in: .whitespaces).count >= 2 else {
            results = []
            return
        }
        isSearching = true
        defer { isSearching = false }
        do {
            results = try await OpenMeteoGeocoder.search(query)
        } catch is CancellationError {
            // A newer search replaced this one.
        } catch {
            results = []
            searchFailed = true
        }
    }

    private func choose(_ place: Place) {
        switch purpose {
        case .destination:
            destination = place
            dismiss()
        case .home:
            homeCityData = place.encoded
            query = ""
            results = []
        }
    }
}
