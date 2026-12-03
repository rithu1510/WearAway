import CoreLocation
import Foundation
import Testing
@testable import WearAway

/// Builds an item with the category's default style and warmth unless overridden.
@MainActor
private func item(
    _ name: String,
    _ category: ClothingCategory,
    _ color: ClothingColor = .white,
    pattern: ClothingPattern = .solid,
    warmth: Int? = nil,
    lastWorn: Date? = nil,
    inLaundry: Bool = false
) -> ClothingItem {
    let item = ClothingItem(
        name: name, category: category, color: color, secondaryColor: nil, pattern: pattern,
        formality: category.defaultFormality, warmth: warmth ?? category.defaultWarmth,
        imageData: Data(), thumbnailData: Data(), suggestedCategory: nil, suggestionConfidence: 0
    )
    item.lastWornDate = lastWorn
    item.isInLaundry = inLaundry
    return item
}

private func weather(_ temperatureF: Double, rain: Double = 0, condition: WeatherCondition = .clear) -> WeatherContext {
    WeatherContext(temperatureF: temperatureF, highF: temperatureF + 5, lowF: temperatureF - 5,
                   precipitationChance: rain, condition: condition)
}

// MARK: - Outfit recommender

@MainActor
@Suite("Outfit recommender")
struct OutfitRecommenderTests {

    @Test("Formal events never get sneakers or T-shirts")
    func formalExcludesCasualPieces() {
        let wardrobe = [
            item("Tee", .tshirt), item("Oxford", .shirt), item("Trousers", .trousers, .navy),
            item("Sneakers", .sneakers), item("Loafers", .formalShoes, .brown)
        ]
        let picks = OutfitRecommender.recommend(from: wardrobe, for: .formal)

        #expect(!picks.isEmpty)
        for outfit in picks {
            #expect(!outfit.items.contains { [.tshirt, .sneakers].contains($0.category) })
        }
    }

    @Test("Items in the laundry never appear")
    func laundryItemsNeverAppear() {
        let washing = item("Blue shirt", .shirt, .blue, inLaundry: true)
        let wardrobe = [washing, item("White shirt", .shirt), item("Chinos", .trousers, .beige)]
        let picks = OutfitRecommender.recommend(from: wardrobe, for: .weekend)

        #expect(!picks.isEmpty)
        #expect(picks.allSatisfy { !$0.items.contains { $0.id == washing.id } })
    }

    @Test("No outfits when everything wearable is in the laundry")
    func allInLaundryGivesNothing() {
        let wardrobe = [item("Shirt", .shirt, inLaundry: true), item("Jeans", .jeans, .blue)]
        #expect(OutfitRecommender.recommend(from: wardrobe, for: .weekend).isEmpty)
    }

    @Test("Something worn yesterday is deprioritised")
    func yesterdayIsDeprioritised() {
        let now = Date.now
        let wornYesterday = item("Worn tee", .tshirt, lastWorn: now.addingTimeInterval(-86_400))
        let fresh = item("Fresh tee", .tshirt)
        let wardrobe = [wornYesterday, fresh, item("Jeans", .jeans, .blue)]

        let best = OutfitRecommender.recommend(from: wardrobe, for: .weekend, now: now).first
        #expect(best?.top?.id == fresh.id)
    }

    @Test("Clashing colours score lower than a classic pairing")
    func clashPairsScoreLower() {
        let green = item("Green trousers", .trousers, .green)
        let navy = item("Navy trousers", .trousers, .navy)
        let wardrobe = [item("Red shirt", .shirt, .red), green, navy]

        let picks = OutfitRecommender.recommend(from: wardrobe, for: .weekend)
        #expect(picks.first?.bottom?.id == navy.id)
        let greenScore = picks.first { $0.bottom?.id == green.id }?.score ?? -.infinity
        #expect((picks.first?.score ?? 0) > greenScore)
    }

    @Test("Shoes are optional — a top and bottom is a complete outfit")
    func shoesAreOptional() {
        let picks = OutfitRecommender.recommend(from: [item("Shirt", .shirt), item("Chinos", .trousers, .beige)], for: .weekend)

        #expect(picks.first?.shoes == nil)
        #expect(picks.first?.top != nil && picks.first?.bottom != nil)
        #expect(picks.first?.reasons.contains { $0.localizedCaseInsensitiveContains("shoes") } == false)
    }

    @Test("Cold weather adds a layer")
    func coldWeatherAddsLayer() {
        let wardrobe = [item("Sweater", .sweater, .gray), item("Jeans", .jeans, .blue), item("Jacket", .jacket, .navy)]
        let best = OutfitRecommender.recommend(from: wardrobe, for: .weekend, weather: weather(40)).first

        #expect(best?.layer?.category == .jacket)
    }

    @Test("Hot weather drops the layer, even at work")
    func hotWeatherDropsLayer() {
        let wardrobe = [item("Tee", .tshirt), item("Trousers", .trousers, .navy), item("Blazer", .blazer, .navy)]
        let best = OutfitRecommender.recommend(from: wardrobe, for: .work, weather: weather(92)).first

        #expect(best != nil)
        #expect(best?.layer == nil)
    }

    @Test("Rain steers away from sandals and shorts")
    func rainAvoidsOpenShoesAndShorts() {
        let wardrobe = [
            item("Tee", .tshirt), item("Shorts", .shorts, .beige), item("Jeans", .jeans, .blue),
            item("Sandals", .sandals, .brown), item("Sneakers", .sneakers)
        ]
        let best = OutfitRecommender.recommend(from: wardrobe, for: .weekend,
                                               weather: weather(70, rain: 0.8, condition: .rain)).first

        #expect(best?.shoes?.category == .sneakers)
        #expect(best?.bottom?.category == .jeans)
    }

    @Test("A disliked combination isn't suggested first again")
    func dislikeChangesTheTopPick() {
        let wardrobe = [item("White shirt", .shirt), item("Blue shirt", .shirt, .blue), item("Chinos", .trousers, .beige)]
        let first = OutfitRecommender.recommend(from: wardrobe, for: .weekend).first
        #expect(first != nil)
        guard let first else { return }

        let next = OutfitRecommender.recommend(from: wardrobe, for: .weekend, dislikes: [OutfitDislike(first)]).first
        #expect(next.map(OutfitRecommender.baseIDs) != OutfitRecommender.baseIDs(first))
    }
}

// MARK: - Sleepwear, sports shoes and shorts

@MainActor
@Suite("New clothing types")
struct NewClothingTypeTests {

    @Test("Sleepwear never appears in a daytime outfit", arguments: Occasion.allCases)
    func sleepwearNeverWorn(occasion: Occasion) {
        let wardrobe = [
            item("Sleep tee", .sleepTop), item("Sleep pants", .sleepPants, .navy), item("Sleep shorts", .sleepShorts, .gray),
            item("Tee", .tshirt), item("Shirt", .shirt), item("Chinos", .trousers, .beige), item("Activewear", .activewear, .black)
        ]
        for outfit in OutfitRecommender.recommend(from: wardrobe, for: occasion) {
            #expect(!outfit.items.contains { $0.category.slot == .sleepwear })
        }
    }

    @Test("Workouts pick sports shoes over everyday sneakers")
    func gymPrefersSportsShoes() {
        let wardrobe = [item("Gym top", .activewear, .black), item("Gym shorts", .shorts, .black),
                        item("Sneakers", .sneakers), item("Runners", .sportsShoes, .gray)]
        let best = OutfitRecommender.recommend(from: wardrobe, for: .active).first

        #expect(best?.shoes?.category == .sportsShoes)
    }

    @Test("Sports shoes stay out of work and dates", arguments: [Occasion.work, .date, .formal])
    func noSportsShoesWhenDressedUp(occasion: Occasion) {
        let wardrobe = [item("Shirt", .shirt), item("Trousers", .trousers, .navy), item("Runners", .sportsShoes)]
        for outfit in OutfitRecommender.recommend(from: wardrobe, for: occasion) {
            #expect(outfit.shoes?.category != .sportsShoes)
        }
    }

    @Test("No kind of shorts at work or formal events", arguments: [Occasion.work, .formal])
    func noShortsWhenDressedUp(occasion: Occasion) {
        let wardrobe = [item("Shirt", .shirt), item("Trousers", .trousers, .navy),
                        item("Casual", .shorts, .beige), item("Denim", .denimShorts, .blue), item("Tailored", .formalShorts, .navy)]
        for outfit in OutfitRecommender.recommend(from: wardrobe, for: occasion) {
            #expect(outfit.bottom?.category.isShorts == false)
        }
    }

    @Test("Formal shorts are fine for a date")
    func formalShortsOnADate() {
        let tailored = item("Tailored shorts", .formalShorts, .navy)
        let picks = OutfitRecommender.recommend(from: [item("Shirt", .shirt), tailored], for: .date)
        #expect(picks.first?.bottom?.id == tailored.id)
    }

    @Test("Rain steers away from denim shorts too")
    func rainAvoidsDenimShorts() {
        let wardrobe = [item("Tee", .tshirt), item("Denim shorts", .denimShorts, .blue), item("Jeans", .jeans, .blue)]
        let rainy = WeatherContext(temperatureF: 72, highF: 75, lowF: 65, precipitationChance: 0.9, condition: .rain)
        #expect(OutfitRecommender.recommend(from: wardrobe, for: .weekend, weather: rainy).first?.bottom?.category == .jeans)
    }

    @Test("Trips pack a sleepwear set instead of a generic reminder")
    func tripPacksSleepwear() async {
        let wardrobe = [
            item("Tee", .tshirt), item("Shirt", .shirt), item("Chinos", .trousers, .beige), item("Sneakers", .sneakers),
            item("Sleep tee", .sleepTop), item("Sleep pants", .sleepPants, .navy), item("Sleep shorts", .sleepShorts, .gray)
        ]
        let request = TripRequest(name: "Test", nights: 3, season: .winter, travelMode: .road, luggage: [.checked],
                                  activities: [], hasLaundryAccess: false)
        let plan = await TripPlanner.plan(request, wardrobe: wardrobe)
        let sleepwear = plan.packed.filter { $0.category.slot == .sleepwear }.map(\.category)

        #expect(Set(sleepwear) == [.sleepTop, .sleepPants])   // pants, not shorts, in winter
        #expect(!plan.essentials.contains("Sleepwear"))
        #expect(!plan.travelOutfit.contains { $0.category.slot == .sleepwear })
    }

    @Test("Without sleepwear in the wardrobe, the checklist still reminds you")
    func tripRemindsWithoutSleepwear() async {
        let request = TripRequest(name: "Test", nights: 2, season: .summer, travelMode: .flight, luggage: [.carryOn],
                                  activities: [], hasLaundryAccess: false)
        let plan = await TripPlanner.plan(request, wardrobe: [item("Tee", .tshirt), item("Chinos", .trousers, .beige)])
        #expect(plan.essentials.contains("Sleepwear"))
    }

    @Test("Gym trips pack sports shoes when there are some")
    func gymTripPacksSportsShoes() async {
        let wardrobe = [item("Tee", .tshirt), item("Gym top", .activewear, .black), item("Chinos", .trousers, .beige),
                        item("Sneakers", .sneakers), item("Runners", .sportsShoes, .gray)]
        let request = TripRequest(name: "Test", nights: 3, season: .spring, travelMode: .road, luggage: [.checked],
                                  activities: [.gym], hasLaundryAccess: false)
        let plan = await TripPlanner.plan(request, wardrobe: wardrobe)
        #expect((plan.packed + plan.travelOutfit).contains { $0.category == .sportsShoes })
    }
}

// MARK: - Editing tags

@MainActor
@Suite("Editing tags")
struct TagEditingTests {

    @Test("Edits stay in the draft until applied")
    func draftDoesNotTouchItem() {
        let shorts = item("Blue shorts", .shorts, .blue)
        var draft = ClothingTagDraft(shorts)
        draft.category = .denimShorts
        draft.color = .navy

        #expect(shorts.category == .shorts)   // nothing saved yet — this is what Cancel relies on
        #expect(shorts.color == .blue)

        draft.apply(to: shorts)
        #expect(shorts.category == .denimShorts)
        #expect(shorts.color == .navy)
    }

    @Test("The confirmation lists exactly what changed")
    func changeSummary() {
        let tee = item("Tee", .tshirt, .white)
        let original = ClothingTagDraft(tee)
        var draft = original
        #expect(draft.changes(from: original).isEmpty)

        draft.category = .sleepTop
        draft.warmth = 2
        #expect(draft.changes(from: original) == ["Type: T-shirt → Sleep T-shirt", "Warmth: 1/5 → 2/5"])
    }

    @Test("A saved correction changes the suggestions")
    func correctionChangesSuggestions() {
        let tee = item("Tee", .tshirt)
        let wardrobe = [tee, item("Chinos", .trousers, .beige)]
        #expect(OutfitRecommender.recommend(from: wardrobe, for: .weekend).first?.top?.id == tee.id)

        // It was actually a sleep T-shirt — once corrected it's no longer offered for the day.
        var draft = ClothingTagDraft(tee)
        draft.category = .sleepTop
        draft.apply(to: tee)
        #expect(OutfitRecommender.recommend(from: wardrobe, for: .weekend).isEmpty)
    }
}

// MARK: - Outing text

@Suite("Outing matcher")
struct OccasionMatchingTests {

    @Test("Free text maps to the right occasion", arguments: [
        ("Dinner date on Friday", Occasion.date),
        ("going for a workout", .active),
        ("job interview tomorrow", .formal),
        ("office meeting", .work),
        ("beach trip", .outdoors),
        ("friend's birthday party", .party),
        ("grabbing drinks with friends", .evening),
        ("just chilling at home", .weekend)
    ])
    func matches(text: String, expected: Occasion) {
        #expect(Occasion.matching(text) == expected)
    }

    @Test("Unrecognised text returns nil")
    func unrecognised() {
        #expect(Occasion.matching("visiting grandma") == nil)
    }
}

// MARK: - Weather

@Suite("Weather")
struct WeatherTests {

    /// A real response captured from api.open-meteo.com.
    private let sample = Data("""
    {"latitude":32.784855,"longitude":-96.80359,"timezone":"America/Chicago",
     "current":{"time":"2026-12-02T23:45","interval":900,"apparent_temperature":62.3,"weather_code":0},
     "daily":{"time":["2026-12-02"],"temperature_2m_max":[75.2],"temperature_2m_min":[56.0],"precipitation_probability_max":[0]}}
    """.utf8)

    @Test("Parses an Open-Meteo response")
    func parsesOpenMeteo() throws {
        let context = try OpenMeteoProvider.parse(sample)
        #expect(context.temperatureF == 62.3)
        #expect(context.highF == 75.2)
        #expect(context.lowF == 56.0)
        #expect(context.precipitationChance == 0)
        #expect(context.condition == .clear)
        #expect(!context.needsLayer)
        #expect(!context.isRainLikely)
    }

    @Test("WMO codes map to conditions", arguments: [
        (0, WeatherCondition.clear), (2, .cloudy), (45, .fog), (61, .rain), (81, .rain), (73, .snow), (95, .storm)
    ])
    func wmoCodes(code: Int, expected: WeatherCondition) {
        #expect(OpenMeteoProvider.condition(forWMOCode: code) == expected)
    }

    @Test("Layer threshold sits around 55°F")
    func layerThreshold() {
        #expect(weather(50).needsLayer)
        #expect(!weather(68).needsLayer)
    }

    @Test("Target warmth runs from light in the heat to heavy in the cold")
    func targetWarmth() {
        #expect(weather(90).targetWarmth == 1)
        #expect(weather(20).targetWarmth == 5)
        #expect(weather(55).targetWarmth == 3)
    }
}

// MARK: - Destination & home-city weather

/// Reports the latitude as the temperature, so tests can see which place was used.
private struct FakeWeatherProvider: WeatherProvider {
    func weather(latitude: Double, longitude: Double) async throws -> WeatherContext {
        WeatherContext(temperatureF: latitude, highF: latitude, lowF: latitude, precipitationChance: 0, condition: .clear)
    }
}

@MainActor
@Suite("Weather location")
struct WeatherLocationTests {

    private let chicago = Place(id: 1, name: "Chicago", region: "Illinois", country: "United States",
                                latitude: 41.85, longitude: -87.65)
    private let frisco = Place(id: 2, name: "Frisco", region: "Texas", country: "United States",
                               latitude: 33.15, longitude: -96.82)
    private let here = CLLocationCoordinate2D(latitude: 32.78, longitude: -96.80)

    @Test("Parses an Open-Meteo geocoding response")
    func parsesGeocoding() throws {
        // Trimmed from a real geocoding-api.open-meteo.com response.
        let data = Data("""
        {"results":[
          {"id":4887398,"name":"Chicago","latitude":41.85003,"longitude":-87.65005,"country_code":"US","country":"United States","admin1":"Illinois"},
          {"id":8922857,"name":"Chicago","latitude":22.33944,"longitude":-104.15972,"country":"Mexico","admin1":"Jalisco"}
        ],"generationtime_ms":0.32}
        """.utf8)
        let places = try OpenMeteoGeocoder.parse(data)

        #expect(places.map(\.displayName) == ["Chicago, Illinois", "Chicago, Jalisco"])
        #expect(places.first?.latitude == 41.85003)
    }

    @Test("No matches parses as an empty list")
    func parsesNoMatches() throws {
        #expect(try OpenMeteoGeocoder.parse(Data(#"{"generationtime_ms":0.1}"#.utf8)).isEmpty)
    }

    @Test("A saved place survives the round trip through @AppStorage data")
    func placeRoundTrip() {
        #expect(Place(encoded: chicago.encoded) == chicago)
        #expect(Place(encoded: nil) == nil)
    }

    @Test("Today's destination beats the current location")
    func destinationWins() async throws {
        let result = try await WeatherLookup.resolve(destination: chicago, home: frisco,
                                                     provider: FakeWeatherProvider()) { here }
        #expect(result.source == .destination(chicago))
        #expect(result.context.temperatureF == chicago.latitude)
    }

    @Test("Current location is used when there's no destination")
    func currentLocationByDefault() async throws {
        let result = try await WeatherLookup.resolve(destination: nil, home: frisco,
                                                     provider: FakeWeatherProvider()) { here }
        #expect(result.source == .currentLocation)
        #expect(result.context.temperatureF == here.latitude)
    }

    @Test("Location denied falls back to the home city")
    func deniedFallsBackToHome() async throws {
        let result = try await WeatherLookup.resolve(destination: nil, home: frisco,
                                                     provider: FakeWeatherProvider()) { throw WeatherError.locationDenied }
        #expect(result.source == .home(frisco))
        #expect(result.context.temperatureF == frisco.latitude)
    }

    @Test("Location denied with no home city reports it")
    func deniedWithoutHomeThrows() async {
        await #expect(throws: WeatherError.self) {
            try await WeatherLookup.resolve(destination: nil, home: nil,
                                            provider: FakeWeatherProvider()) { throw WeatherError.locationDenied }
        }
    }
}

// MARK: - Training data export

@Suite("Training data export")
struct TrainingDataExportTests {

    private func row(_ label: String, suggested: String?) -> TrainingDataExporter.Row {
        TrainingDataExporter.Row(id: UUID(), label: label, suggestedLabel: suggested, confidence: 0.4,
                                 color: "navy", pattern: "solid", formality: 2, warmth: 3,
                                 wasCorrected: suggested != nil && suggested != label,
                                 imageData: Data([0xFF, 0xD8, 0xFF, 0xD9]))
    }

    @Test("Writes a non-empty zip")
    func writesZip() async throws {
        let url = try await TrainingDataExporter.export([row("jeans", suggested: "trousers"), row("shirt", suggested: "shirt")])
        let size = try #require(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)

        #expect(url.pathExtension == "zip")
        #expect(size > 0)
    }

    @MainActor
    @Test("Only-corrected filter keeps just the corrections")
    func onlyCorrectedFilter() {
        let corrected = item("Jeans", .jeans, .blue)
        corrected.suggestedCategoryRaw = ClothingCategory.trousers.rawValue
        let confirmed = item("Shirt", .shirt)
        confirmed.suggestedCategoryRaw = ClothingCategory.shirt.rawValue

        let rows = TrainingDataExporter.rows(from: [corrected, confirmed], onlyCorrected: true)
        #expect(rows.map(\.id) == [corrected.id])
        #expect(rows.first?.suggestedLabel == "trousers")
    }
}

// MARK: - Trip planner

@MainActor
@Suite("Trip planner")
struct TripPlannerTests {

    private func sampleWardrobe() -> [ClothingItem] {
        [
            item("White tee", .tshirt), item("Black tee", .tshirt, .black), item("Grey tee", .tshirt, .gray),
            item("Oxford", .shirt), item("Grey sweater", .sweater, .gray), item("Hoodie", .hoodie, .black),
            item("Jeans", .jeans, .blue), item("Chinos", .trousers, .beige), item("Shorts", .shorts, .beige),
            item("Denim jacket", .jacket, .blue), item("Wool coat", .coat, .gray),
            item("Sneakers", .sneakers), item("Boots", .boots, .brown), item("Sandals", .sandals, .brown)
        ]
    }

    private func request(_ season: TripSeason, _ mode: TravelMode, _ luggage: Set<LuggageSize>, nights: Int = 4) -> TripRequest {
        TripRequest(name: "Test", nights: nights, season: season, travelMode: mode, luggage: luggage,
                    activities: [.sightseeing], hasLaundryAccess: false)
    }

    @Test("Packed clothes fit — every single bag and combination", arguments: [
        Set<LuggageSize>([.personalItem]), [.carryOn], [.checked],
        [.carryOn, .personalItem], [.checked, .personalItem], [.checked, .carryOn, .personalItem]
    ])
    func fitsTheBags(luggage: Set<LuggageSize>) async {
        let trip = request(.spring, .flight, luggage)
        let plan = await TripPlanner.plan(trip, wardrobe: sampleWardrobe())
        let used = TripPlanner.packedVolume(plan.packed) + TripPlanner.essentialsVolume(days: trip.days)
        #expect(used <= luggage.packingSpace)

        // And each bag on its own isn't over-stuffed.
        let bags = TripPlanner.assignToBags(plan.packed, bags: luggage, days: trip.days)
        #expect(Set(bags.map(\.bag)) == luggage)
        for contents in bags {
            #expect(contents.used <= contents.bag.capacity, "\(contents.bag) is over-full")
        }
        #expect(bags.flatMap(\.items).count == plan.packed.count)
    }

    @Test("A second bag lets you pack more")
    func moreBagsPackMore() async {
        let wardrobe = sampleWardrobe()
        let small = await TripPlanner.plan(request(.spring, .flight, [.personalItem], nights: 7), wardrobe: wardrobe)
        let more = await TripPlanner.plan(request(.spring, .flight, [.personalItem, .carryOn], nights: 7), wardrobe: wardrobe)
        #expect(more.packed.count > small.packed.count)
    }

    @Test("With a checked bag, a spare outfit and the essentials ride in the cabin bag")
    func spareOutfitInCabin() async {
        let trip = request(.spring, .flight, [.checked, .carryOn], nights: 5)
        let plan = await TripPlanner.plan(trip, wardrobe: sampleWardrobe())
        let bags = TripPlanner.assignToBags(plan.packed, bags: trip.luggage, days: trip.days)
        let cabin = bags.first { $0.bag == .carryOn }
        let checked = bags.first { $0.bag == .checked }

        #expect(cabin?.holdsEssentials == true)
        #expect(cabin?.items.contains { $0.category.slot == .top } == true)
        #expect(cabin?.items.contains { $0.category.slot == .bottom } == true)
        // Bulky shoes go in the hold.
        #expect(cabin?.items.contains { $0.category.slot == .shoes } == false)
        #expect(checked?.items.isEmpty == false)
        #expect(plan.tips.contains { $0.contains("spare outfit") })
        #expect(!plan.essentials.contains { $0.hasPrefix("Liquids") })   // big liquids can go in the hold
    }

    @Test("Cabin-only trips keep the liquids reminder")
    func cabinOnlyKeepsLiquidsRule() async {
        let plan = await TripPlanner.plan(request(.spring, .flight, [.carryOn, .personalItem]), wardrobe: sampleWardrobe())
        #expect(plan.essentials.contains { $0.hasPrefix("Liquids") })
    }

    @Test("Combined bags hold more shoes, up to a sensible limit")
    func combinedShoeLimit() {
        #expect(Set<LuggageSize>([.personalItem]).maxShoes == 2)
        #expect(Set<LuggageSize>([.carryOn, .personalItem]).maxShoes == 4)
        #expect(Set<LuggageSize>([.checked, .carryOn, .personalItem]).maxShoes == 5)
    }

    @Test("Laundry items are never packed")
    func laundryNeverPacked() async {
        var wardrobe = sampleWardrobe()
        let washing = item("Favourite tee", .tshirt, .navy, inLaundry: true)
        wardrobe.append(washing)
        let plan = await TripPlanner.plan(request(.summer, .road, [.checked]), wardrobe: wardrobe)

        #expect(!(plan.travelOutfit + plan.packed).contains { $0.id == washing.id })
    }

    @Test("Winter flights wear the coat rather than pack it")
    func winterFlightWearsCoat() async {
        let plan = await TripPlanner.plan(request(.winter, .flight, [.personalItem], nights: 3), wardrobe: sampleWardrobe())
        #expect(plan.travelOutfit.contains { $0.category == .coat })
    }

    @Test("Summer trips don't pack sweaters")
    func summerSkipsSweaters() async {
        let plan = await TripPlanner.plan(request(.summer, .flight, [.carryOn]), wardrobe: sampleWardrobe())
        #expect(!plan.packed.contains { $0.category == .sweater })
    }
}
