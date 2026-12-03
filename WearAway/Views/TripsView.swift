import SwiftData
import SwiftUI

// MARK: - Trip list

/// Trips tab: saved trips and a button to plan a new one.
struct TripsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Trip.startDate) private var trips: [Trip]
    @State private var path: [Trip] = []
    @State private var isPlanning = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GradientBanner(
                        colors: [.teal, .blue],
                        symbolName: "suitcase.rolling.fill",
                        title: "Pack for a trip",
                        subtitle: "Tell us where you're going and how you're travelling — we'll pick clothes from your wardrobe that fit your bag."
                    ) {
                        Button("Plan a trip", systemImage: "plus") { isPlanning = true }
                            .glassButton()
                            .controlSize(.small)
                    }

                    if trips.isEmpty {
                        ContentUnavailableView(
                            "No trips yet",
                            systemImage: "airplane.departure",
                            description: Text("Plan your first trip to get a packing list.")
                        )
                        .padding(.vertical, 24)
                    } else {
                        ForEach(trips) { trip in
                            NavigationLink(value: trip) {
                                TripRow(trip: trip)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    modelContext.delete(trip)
                                }
                            }
                        }
                    }
                }
                .padding()
            }
            .background(AppBackground(colors: [.teal, .blue]))
            .navigationTitle("Trips")
            .navigationDestination(for: Trip.self) { trip in
                TripDetailView(trip: trip)
            }
            .sheet(isPresented: $isPlanning) {
                TripPlannerSheet { trip in
                    path.append(trip)
                }
            }        }
    }
}

private struct TripRow: View {
    let trip: Trip

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: trip.travelMode.symbolName)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(
                    LinearGradient(colors: trip.season.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: .rect(cornerRadius: 14)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(trip.name)
                    .font(.headline)
                Text("\(trip.startDate.formatted(date: .abbreviated, time: .omitted)) · \(trip.days) days · \(trip.season.title)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                let total = trip.packItemIDs.count
                if total > 0 {
                    ProgressView(value: Double(trip.packedItemIDs.count), total: Double(total)) {
                        Text("\(trip.packedItemIDs.count) of \(total) packed")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding()
        .glassCard(cornerRadius: 20)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Planner form

/// Collects the trip details, then runs the planner and saves the trip.
struct TripPlannerSheet: View {
    var onCreate: (Trip) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var wardrobe: [ClothingItem]

    @State private var name = ""
    @State private var startDate = Date.now
    @State private var nights = 3
    @State private var season = TripSeason.likely(for: .now)
    @State private var hasPickedSeason = false
    @State private var travelMode = TravelMode.flight
    @State private var luggage: Set<LuggageSize> = [.carryOn]
    @State private var activities: Set<TripActivity> = [.sightseeing]
    @State private var hasLaundryAccess = false
    @State private var isGenerating = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Where & when") {
                    TextField("Destination, e.g. Goa or New York", text: $name)
                    DatePicker("Leaving", selection: $startDate, displayedComponents: .date)
                    Stepper(value: $nights, in: 1...30) {
                        LabeledContent("Nights", value: "\(nights) (\(nights + 1) days)")
                    }
                }

                Section("Season") {
                    Picker("Season", selection: Binding(
                        get: { season },
                        set: { season = $0; hasPickedSeason = true }
                    )) {
                        ForEach(TripSeason.allCases) { option in
                            Label(option.title, systemImage: option.symbolName).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Getting there") {
                    Picker("Travel by", selection: $travelMode) {
                        ForEach(TravelMode.allCases) { mode in
                            Label(mode.title, systemImage: mode.symbolName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    ForEach(LuggageSize.allCases) { option in
                        Button {
                            // Any combination, but always at least one bag.
                            if luggage.contains(option) {
                                if luggage.count > 1 { luggage.remove(option) }
                            } else {
                                luggage.insert(option)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: option.symbolName)
                                    .font(.title3)
                                    .frame(width: 30)
                                    .foregroundStyle(.tint)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.title(for: travelMode))
                                        .foregroundStyle(.primary)
                                    Text(option.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: luggage.contains(option) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(luggage.contains(option) ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                            }
                        }
                        .accessibilityAddTraits(luggage.contains(option) ? .isSelected : [])
                    }
                } header: {
                    Text("Your bags")
                } footer: {
                    Text(luggage.count > 1
                         ? "Packing across \(luggage.title(for: travelMode)). The list fills all of them and shows what goes in each, with room left for underwear, socks and toiletries."
                         : "Pick every bag you're taking. The list is sized to fit, with room left for underwear, socks and toiletries.")
                }

                Section("What are you doing there?") {
                    ForEach(TripActivity.allCases) { activity in
                        Button {
                            if activities.contains(activity) {
                                activities.remove(activity)
                            } else {
                                activities.insert(activity)
                            }
                        } label: {
                            HStack {
                                Label(activity.title, systemImage: activity.symbolName)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if activities.contains(activity) {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                        .accessibilityAddTraits(activities.contains(activity) ? .isSelected : [])
                    }
                }

                Section {
                    Toggle("Laundry available there", isOn: $hasLaundryAccess)
                } footer: {
                    Text("With a washing machine you can pack less and re-wear clothes.")
                }

                let inLaundry = wardrobe.count(where: \.isInLaundry)
                if inLaundry > 0 {
                    Section {
                        Label("\(inLaundry) item\(inLaundry == 1 ? " is" : "s are") in the laundry and won't be packed.",
                              systemImage: "washer")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground(colors: season.colors))
            .navigationTitle("Plan a trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: createTrip) {
                    Group {
                        if isGenerating {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Picking your clothes…")
                            }
                        } else {
                            Label("Pack my bag", systemImage: "sparkles")
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .glassButton(prominent: true)
                .controlSize(.large)
                .disabled(isGenerating)
                .padding()
            }
            // Keep the season in step with the date until the user picks one themselves.
            .onChange(of: startDate) {
                if !hasPickedSeason { season = TripSeason.likely(for: startDate) }
            }
            .interactiveDismissDisabled(isGenerating)
        }
    }

    private func createTrip() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trip = Trip(
            name: trimmed.isEmpty ? "Trip on \(startDate.formatted(.dateTime.month(.abbreviated).day()))" : trimmed,
            startDate: startDate, nights: nights, season: season, travelMode: travelMode,
            luggage: luggage, activities: activities, hasLaundryAccess: hasLaundryAccess
        )
        isGenerating = true
        Task {
            let plan = await TripPlanner.plan(trip.request, wardrobe: wardrobe)
            trip.apply(plan)
            modelContext.insert(trip)
            try? modelContext.save()
            isGenerating = false
            dismiss()
            onCreate(trip)
        }
    }
}

// MARK: - Packing list

/// A trip's packing list: travel-day outfit, clothes to pack, essentials and tips — all checkable.
struct TripDetailView: View {
    @Bindable var trip: Trip

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var wardrobe: [ClothingItem]
    @State private var isRegenerating = false
    @State private var isConfirmingDelete = false
    @State private var didSendToLaundry = false

    private var itemsByID: [UUID: ClothingItem] {
        Dictionary(wardrobe.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private var travelOutfit: [ClothingItem] { trip.travelOutfitIDs.compactMap { itemsByID[$0] } }
    private var packItems: [ClothingItem] { trip.packItemIDs.compactMap { itemsByID[$0] } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GradientBanner(
                    colors: trip.season.colors,
                    symbolName: trip.season.symbolName,
                    title: trip.name,
                    subtitle: "\(trip.startDate.formatted(date: .abbreviated, time: .omitted)) · \(trip.days) days · \(trip.travelMode.title) · \(trip.luggage.title(for: trip.travelMode))"
                ) {
                    Label(trip.plannedWithAppleIntelligence ? "Picked by Apple Intelligence" : "Picked by on-device rules",
                          systemImage: trip.plannedWithAppleIntelligence ? "apple.intelligence" : "gearshape.2.fill")
                        .font(.caption.weight(.semibold))
                }

                if !travelOutfit.isEmpty {
                    section("Wear on the travel day", systemImage: trip.travelMode.symbolName) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(travelOutfit) { item in
                                    VStack(spacing: 6) {
                                        ClothingImageView(data: item.thumbnailData, placeholderSymbol: item.category.symbolName)
                                            .frame(width: 90, height: 116)
                                            .clipShape(.rect(cornerRadius: 12))
                                        Text(item.name)
                                            .font(.caption2)
                                            .lineLimit(1)
                                            .frame(width: 90)
                                    }
                                    .accessibilityElement(children: .combine)
                                }
                            }
                        }
                    }
                }

                ForEach(TripPlanner.assignToBags(packItems, bags: trip.luggage, days: trip.days)) { contents in
                    bagSection(contents)
                }

                section("Essentials", systemImage: "checklist") {
                    ForEach(trip.essentials, id: \.self) { essential in
                        checkRow(
                            isChecked: trip.packedEssentials.contains(essential),
                            toggle: { toggle(essential, in: \.packedEssentials) }
                        ) {
                            Text(essential)
                        }
                    }
                }

                if !trip.tips.isEmpty {
                    section("Packing tips", systemImage: "lightbulb.fill") {
                        ForEach(trip.tips, id: \.self) { tip in
                            Label(tip, systemImage: "checkmark.seal")
                                .font(.subheadline)
                        }
                    }
                }

                VStack(spacing: 10) {
                    Button {
                        regenerate()
                    } label: {
                        Label(isRegenerating ? "Re-packing…" : "Re-pack with my current wardrobe",
                              systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    .disabled(isRegenerating)

                    Button {
                        sendToLaundry()
                    } label: {
                        Label(didSendToLaundry ? "Sent to the laundry" : "Back from the trip — send clothes to laundry",
                              systemImage: didSendToLaundry ? "checkmark.circle.fill" : "washer")
                            .frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    .disabled(didSendToLaundry)
                }
                .controlSize(.large)
            }
            .padding()
        }
        .background(AppBackground(colors: trip.season.colors))
        .navigationTitle(trip.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .destructiveAction) {
                Button("Delete trip", systemImage: "trash", role: .destructive) {
                    isConfirmingDelete = true
                }
            }
        }
        .confirmationDialog("Delete \"\(trip.name)\"?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                dismiss()
                modelContext.delete(trip)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The packing list will be removed. Your clothes stay in your wardrobe.")
        }
    }

    // MARK: Pieces

    /// One bag: how full it is, then a checklist of what goes in it.
    private func bagSection(_ contents: TripPlanner.BagContents) -> some View {
        let fraction = contents.fill
        let packedCount = contents.items.count { trip.packedItemIDs.contains($0.id) }
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("\(contents.bag.title(for: trip.travelMode)) (\(packedCount)/\(contents.items.count))",
                          systemImage: contents.bag.symbolName)
                        .font(.headline)
                    Spacer()
                    Text("\(Int((fraction * 100).rounded()))% full")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(fraction > 0.95 ? .orange : .secondary)
                }
                ProgressView(value: fraction)
                    .tint(fraction > 0.95 ? .orange : .accentColor)
                if contents.holdsEssentials {
                    Text("Also holds your underwear, socks and toiletries.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)

            if contents.items.isEmpty {
                Text(trip.luggage.count > 1 ? "No clothes in this one — it's for your essentials." : "Nothing extra to pack — the travel outfit covers it.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(contents.items) { item in
                checkRow(
                    isChecked: trip.packedItemIDs.contains(item.id),
                    toggle: { toggle(item.id, in: \.packedItemIDs) }
                ) {
                    HStack(spacing: 10) {
                        ClothingImageView(data: item.thumbnailData, placeholderSymbol: item.category.symbolName)
                            .frame(width: 40, height: 48)
                            .clipShape(.rect(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                            Text(item.category.displayName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 20)
    }

    private func section<Content: View>(_ title: String, systemImage: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.headline)
            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 20)
    }

    private func checkRow<Label: View>(isChecked: Bool, toggle: @escaping () -> Void,
                                       @ViewBuilder label: () -> Label) -> some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isChecked ? Color.accentColor : .secondary)
                label()
                    .strikethrough(isChecked)
                    .opacity(isChecked ? 0.55 : 1)
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChecked ? .isSelected : [])
    }

    // MARK: Actions

    private func toggle<Value: Equatable>(_ value: Value, in keyPath: ReferenceWritableKeyPath<Trip, [Value]>) {
        withAnimation(.snappy) {
            if let index = trip[keyPath: keyPath].firstIndex(of: value) {
                trip[keyPath: keyPath].remove(at: index)
            } else {
                trip[keyPath: keyPath].append(value)
            }
        }
    }

    private func regenerate() {
        isRegenerating = true
        Task {
            let plan = await TripPlanner.plan(trip.request, wardrobe: wardrobe)
            withAnimation { trip.apply(plan) }
            try? modelContext.save()
            isRegenerating = false
        }
    }

    /// Everything that went on the trip needs a wash.
    private func sendToLaundry() {
        withAnimation {
            for item in travelOutfit + packItems { item.isInLaundry = true }
            didSendToLaundry = true
        }
        try? modelContext.save()
    }
}

#Preview {
    TripsView()
        .modelContainer(for: [ClothingItem.self, Trip.self], inMemory: true)
}
