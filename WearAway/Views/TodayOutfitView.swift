import SwiftData
import SwiftUI

/// Which weather the user asked for: today's destination and/or the home-city fallback.
private struct WeatherRequest: Equatable {
    var destination: Place?
    var home: Place?
}

/// Where today's weather is at.
private enum WeatherState: Equatable {
    case loading
    case loaded(ResolvedWeather, fetchedAt: Date, request: WeatherRequest)
    case locationDenied
    case unavailable

    var resolved: ResolvedWeather? {
        if case .loaded(let resolved, _, _) = self { resolved } else { nil }
    }

    var context: WeatherContext? { resolved?.context }
}

/// Everything a recommendation depends on. The wardrobe and dislike parts are fingerprints
/// (IDs + the fields that affect scoring), so swapping, re-tagging, adding or removing anything
/// recomputes — but logging "Wear it" (which only changes wear history) doesn't swap the outfit.
private struct RecommendationKey: Equatable {
    var occasion: Occasion
    var wardrobe: Int
    var weather: WeatherContext?
    var dislikes: Int
}

/// Home-screen card: today's recommended outfit for the current occasion and weather,
/// with the reasons behind it and Wear it / Shuffle / Not for me actions.
struct TodayOutfitView: View {
    let wardrobe: [ClothingItem]

    @Environment(\.modelContext) private var modelContext
    @Query private var dislikedOutfits: [DislikedOutfit]
    @AppStorage("homeCity") private var homeCityData: Data?
    @State private var destination: Place?
    @State private var weather = WeatherState.loading
    @State private var isChoosingWeatherPlace = false
    @State private var undoableDislike: DislikedOutfit?
    @State private var occasion = Occasion.current()
    @State private var suggestions: [OutfitSuggestion] = []
    @State private var index = 0
    @State private var outingText = ""
    @State private var outingNotRecognised = false
    @FocusState private var isOutingFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Colour banner for the occasion being dressed for.
            GradientBanner(
                colors: occasion.colors,
                symbolName: occasion.symbolName,
                title: occasion.title,
                subtitle: occasion.subtitle
            ) {
                Menu {
                    Picker("Occasion", selection: $occasion) {
                        ForEach(Occasion.allCases) { option in
                            Label(option.title, systemImage: option.symbolName).tag(option)
                        }
                    }
                } label: {
                    Label("Change", systemImage: "chevron.up.chevron.down")
                        .font(.subheadline.weight(.semibold))
                }
                .glassButton()
                .controlSize(.small)
            }
            .animation(.smooth, value: occasion)

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Today's outfit")
                        .font(.title2.bold())
                    Spacer()
                    weatherBadge
                }

                // Asking where they're headed only helps once there's a real choice to make.
                if possibleOutfitCount >= 2 {
                    outingPrompt
                }

                if let outfit = currentOutfit {
                    outfitContent(outfit)
                } else {
                    ContentUnavailableView(
                        "Not enough clothes for \(occasion.title.lowercased()) yet",
                        systemImage: "tshirt",
                        description: Text(wardrobe.contains(where: \.isInLaundry)
                            ? "Add at least one top and one bottom (or a dress) that suit this occasion, or bring some clothes back from the laundry."
                            : "Add at least one top and one bottom (or a dress) that suit this occasion.")
                    )
                }
            }
            .padding()
            .glassCard()
            .overlay(alignment: .bottom) {
                if let pending = undoableDislike {
                    undoToast(pending)
                        .padding(12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .task(id: recommendationKey) {
            suggestions = OutfitRecommender.recommend(
                from: wardrobe, for: occasion,
                weather: weather.context,
                dislikes: dislikedOutfits.map(\.dislike)
            )
            index = 0
        }
        .task(id: weatherRequest) { await loadWeather() }
        // The undo offer disappears after a few seconds.
        .task(id: undoableDislike?.persistentModelID) {
            guard undoableDislike != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            withAnimation { undoableDislike = nil }
        }
        .sheet(isPresented: $isChoosingWeatherPlace) {
            WeatherPlaceView(destination: $destination)
        }
    }

    private var recommendationKey: RecommendationKey {
        var hasher = Hasher()
        for item in wardrobe {
            hasher.combine(item.id)
            hasher.combine(item.isInLaundry)
            hasher.combine(item.categoryRaw)
            hasher.combine(item.colorRaw)
            hasher.combine(item.patternRaw)
            hasher.combine(item.formalityRaw)
            hasher.combine(item.warmth)
            hasher.combine(item.isFavorite)
        }
        var dislikeHasher = Hasher()
        for dislike in dislikedOutfits {
            dislikeHasher.combine(dislike.persistentModelID)
            dislikeHasher.combine(dislike.date)
        }
        return RecommendationKey(occasion: occasion, wardrobe: hasher.finalize(),
                                 weather: weather.context, dislikes: dislikeHasher.finalize())
    }

    // MARK: - Weather

    private var weatherRequest: WeatherRequest {
        WeatherRequest(destination: destination, home: Place(encoded: homeCityData))
    }

    /// Tapping the badge lets the user pick today's destination or set a home city.
    @ViewBuilder
    private var weatherBadge: some View {
        switch weather {
        case .loading:
            ProgressView()
                .controlSize(.small)
        case .loaded(let resolved, _, _):
            let context = resolved.context
            Button {
                isChoosingWeatherPlace = true
            } label: {
                VStack(alignment: .trailing, spacing: 1) {
                    Label(context.summary, systemImage: context.condition.symbolName)
                        .font(.subheadline.weight(.semibold))
                        .symbolRenderingMode(.multicolor)
                    Label(resolved.source.label ?? "Here", systemImage: resolved.source == .currentLocation ? "location.fill" : "mappin")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Weather \(resolved.source.label.map { "in \($0)" } ?? "here"): \(context.summary), high \(Int(context.highF)), low \(Int(context.lowF))")
            .accessibilityHint("Choose where to check the weather")
        case .locationDenied:
            Button("Set home city", systemImage: "location.slash") {
                isChoosingWeatherPlace = true
            }
            .font(.caption)
            .glassButton()
            .controlSize(.small)
        case .unavailable:
            HStack(spacing: 6) {
                Button("Choose a city", systemImage: "mappin") { isChoosingWeatherPlace = true }
                Button("Retry weather", systemImage: "arrow.clockwise") {
                    Task { await loadWeather(force: true) }
                }
            }
            .font(.caption)
            .labelStyle(.iconOnly)
        }
    }

    /// Fetches the weather for today's destination, here, or the home city — reusing it for
    /// half an hour unless the user changes where they want it from.
    private func loadWeather(force: Bool = false) async {
        let request = weatherRequest
        if !force, case .loaded(_, let fetchedAt, let previous) = weather,
           previous == request, Date.now.timeIntervalSince(fetchedAt) < 1800 {
            return
        }
        weather = .loading
        do {
            let resolved = try await WeatherLookup.resolve(destination: request.destination, home: request.home)
            weather = .loaded(resolved, fetchedAt: .now, request: request)
        } catch WeatherError.locationDenied, WeatherError.locationUnavailable {
            weather = .locationDenied
        } catch {
            weather = .unavailable
        }
    }

    private var currentOutfit: OutfitSuggestion? {
        suggestions.isEmpty ? nil : suggestions[index % suggestions.count]
    }

    /// Clothes that aren't in the laundry.
    private var available: [ClothingItem] {
        wardrobe.filter { !$0.isInLaundry }
    }

    /// Distinct outfits the available clothes can make: every top + bottom pair, plus each dress.
    /// Shoes and layers don't count — they're optional extras.
    private var possibleOutfitCount: Int {
        let clothes = available
        let tops = clothes.count { $0.category.slot == .top }
        let bottoms = clothes.count { $0.category.slot == .bottom }
        let dresses = clothes.count { $0.category.slot == .onePiece }
        return tops * bottoms + dresses
    }

    /// Free-text "where are you headed?" box plus one-tap suggestions.
    private var outingPrompt: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Where are you headed?")
                .font(.headline)

            HStack {
                TextField("e.g. dinner date, gym, job interview", text: $outingText)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.go)
                    .focused($isOutingFieldFocused)
                    .onSubmit(applyOutingText)
                    .onChange(of: outingText) { outingNotRecognised = false }

                Button("Style me", systemImage: "sparkles", action: applyOutingText)
                    .labelStyle(.iconOnly)
                    .glassButton(prominent: true)
                    .disabled(outingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if outingNotRecognised {
                Text("Not sure what to wear for that — try one of these:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Occasion.allCases) { option in
                        Button {
                            select(option)
                        } label: {
                            Label(option.title, systemImage: option.symbolName)
                        }
                        .glassButton(prominent: option == occasion)
                        .controlSize(.small)
                        .tint(option == occasion ? option.colors[0] : nil)
                        .accessibilityAddTraits(option == occasion ? .isSelected : [])
                    }
                }
            }
        }
    }

    /// Matches the typed outing to an occasion, or asks the user to pick one.
    private func applyOutingText() {
        let text = outingText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let match = Occasion.matching(text) {
            select(match)
            outingText = ""
        } else {
            outingNotRecognised = true
        }
    }

    private func select(_ option: Occasion) {
        withAnimation { occasion = option }
        outingNotRecognised = false
        isOutingFieldFocused = false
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
            .glassButton(prominent: true)
            .disabled(isWornToday(outfit))

            if suggestions.count > 1 {
                Button {
                    withAnimation { index = (index + 1) % suggestions.count }
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                        .frame(maxWidth: .infinity)
                }
                .glassButton()
            }

            Button("Not for me", systemImage: "hand.thumbsdown") {
                dislike(outfit)
            }
            .labelStyle(.iconOnly)
            .glassButton()
        }
        .controlSize(.large)

        if suggestions.count > 1 {
            Text("Option \(index % suggestions.count + 1) of \(suggestions.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }

        if weather.context != nil {
            Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    /// Remembers the dislike; the recommender then avoids this combination and its colour pairing.
    /// Saving changes the recommendation key, so a fresh pick appears straight away.
    private func dislike(_ outfit: OutfitSuggestion) {
        let dislike = DislikedOutfit(outfit)
        withAnimation {
            modelContext.insert(dislike)
            undoableDislike = dislike
        }
        try? modelContext.save()
    }

    private func undoDislike(_ dislike: DislikedOutfit) {
        withAnimation {
            modelContext.delete(dislike)
            undoableDislike = nil
        }
        try? modelContext.save()
    }

    private func undoToast(_ dislike: DislikedOutfit) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.thumbsdown.fill")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Got it — we'll skip that combo.")
                .font(.subheadline)
            Spacer(minLength: 0)
            Button("Undo") { undoDislike(dislike) }
                .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.thickMaterial, in: .capsule)
        .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Undo") { undoDislike(dislike) }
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
