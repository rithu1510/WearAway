import Foundation

/// Everything the user tells us about a trip.
struct TripRequest {
    var name: String
    var nights: Int
    var season: TripSeason
    var travelMode: TravelMode
    /// One or more bags; their space is pooled.
    var luggage: Set<LuggageSize>
    var activities: Set<TripActivity>
    var hasLaundryAccess: Bool

    var days: Int { nights + 1 }
}

/// The result: what to wear on the travel day, what goes in the bag, plus extras.
struct PackingPlan {
    var travelOutfit: [ClothingItem]
    var packed: [ClothingItem]
    var essentials: [String]
    var tips: [String]
    var usedAppleIntelligence: Bool
}

extension ClothingCategory {
    /// Rough space an item takes in a bag, in "folded T-shirt" units.
    var packingVolume: Double {
        switch self {
        case .tshirt, .activewear, .accessory, .sleepTop: 1
        case .shirt, .denimShorts: 1.3
        case .shorts, .formalShorts, .skirt, .sleepShorts: 1
        case .dress, .sleepPants: 1.5
        case .trousers: 2
        case .jeans: 2.5
        case .sweater, .blazer: 3
        case .hoodie: 3.5
        case .jacket: 4
        case .sandals: 2
        case .sneakers, .sportsShoes, .formalShoes: 5
        case .boots: 7
        case .coat: 7
        }
    }
}

/// Plans a trip's packing list.
///
/// Apple Intelligence (iOS 27+) picks the specific pieces and writes trip-specific tips.
/// This planner sets the targets it works to — how many tops, bottoms, layers and shoes,
/// and how much bag space — and then checks its answer: unknown or duplicate picks are
/// dropped, gaps are filled from the best-ranked items, and the bag is trimmed until it fits.
/// Without Apple Intelligence the same rules build the whole list.
enum TripPlanner {

    static func plan(_ request: TripRequest, wardrobe: [ClothingItem]) async -> PackingPlan {
        // Laundry items can't be packed; accessories are left to the user.
        let available = wardrobe.filter { !$0.isInLaundry && $0.category.slot != .accessory }
        let targets = Targets(request)
        let scores = Dictionary(available.map { ($0.id, score($0, request)) }, uniquingKeysWith: { a, _ in a })

        var selection: Selection?
        var aiTips: [String] = []
        if #available(iOS 27.0, *) {
            let candidates = shortlist(available, scores: scores)
            if let suggestion = await AppleIntelligencePacker.suggest(
                for: summary(request, targets: targets), candidates: candidates.map(\.candidate)
            ) {
                let lookup = Dictionary(candidates.map { ($0.candidate.shortID, $0.item) }, uniquingKeysWith: { a, _ in a })
                selection = Selection(
                    travel: suggestion.travelOutfit.compactMap { lookup[$0] },
                    packed: suggestion.packed.compactMap { lookup[$0] }
                )
                aiTips = suggestion.tips
            }
        }

        var notes: [String] = []
        let final = normalize(selection ?? Selection(), available: available, scores: scores,
                              targets: targets, request: request, notes: &notes)
        if request.luggage.contains(.checked), let cabin = request.luggage.ordered.first(where: { $0 != .checked }) {
            notes.append("A spare outfit and your toiletries are in your \(cabin.title(for: request.travelMode).lowercased()) — in case the checked bag is delayed.")
        }

        let tips = (aiTips + notes).reduce(into: [String]()) { result, tip in
            let trimmed = tip.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !result.contains(trimmed) { result.append(trimmed) }
        }

        return PackingPlan(
            travelOutfit: final.travel,
            packed: final.packed,
            essentials: essentials(for: request, packsSleepwear: final.packed.contains { $0.category.slot == .sleepwear }),
            tips: Array(tips.prefix(6)),
            usedAppleIntelligence: selection != nil
        )
    }

    /// Space used by clothes in the bag (the travel outfit is worn, so it doesn't count).
    static func packedVolume(_ items: [ClothingItem]) -> Double {
        items.map(\.category.packingVolume).reduce(0, +)
    }

    /// Space kept free for underwear, socks and toiletries.
    static func essentialsVolume(days: Int) -> Double {
        3 + min(Double(days), 10) * 0.4
    }

    /// What goes in one bag, and how full it is (essentials included).
    struct BagContents: Identifiable {
        var bag: LuggageSize
        var items: [ClothingItem]
        var used: Double
        var holdsEssentials: Bool
        var id: LuggageSize { bag }
        var fill: Double { min(used / bag.capacity, 1) }
    }

    /// Splits the packed clothes across the trip's bags:
    /// - toiletries and underwear go in the main cabin bag (carry-on, else personal bag) so they're at hand;
    /// - with a checked bag, a spare top and bottom ride in the cabin in case the checked bag is delayed;
    /// - everything else fills the biggest bag first, bulkiest pieces first.
    static func assignToBags(_ packed: [ClothingItem], bags: Set<LuggageSize>, days: Int) -> [BagContents] {
        let ordered = bags.ordered
        guard let biggest = ordered.first else { return [] }
        let cabin = ordered.first { $0 != .checked }
        let essentialsBag = cabin ?? biggest

        var contents = Dictionary(uniqueKeysWithValues: ordered.map {
            ($0, BagContents(bag: $0, items: [], used: 0, holdsEssentials: $0 == essentialsBag))
        })
        contents[essentialsBag]?.used = essentialsVolume(days: days)

        func free(_ bag: LuggageSize) -> Double { bag.capacity - (contents[bag]?.used ?? 0) }
        func put(_ item: ClothingItem, in bag: LuggageSize) {
            contents[bag]?.items.append(item)
            contents[bag]?.used += item.category.packingVolume
        }

        var remaining = packed
        if bags.contains(.checked), let cabin {
            for slot in [OutfitSlot.top, .bottom] {
                if let index = remaining.firstIndex(where: { $0.category.slot == slot }),
                   remaining[index].category.packingVolume <= free(cabin) {
                    put(remaining.remove(at: index), in: cabin)
                }
            }
        }
        for item in remaining.sorted(by: { $0.category.packingVolume > $1.category.packingVolume }) {
            let volume = item.category.packingVolume
            let target = ordered.first { free($0) >= volume }
                ?? ordered.max { free($0) < free($1) }
                ?? biggest
            put(item, in: target)
        }
        return ordered.compactMap { contents[$0] }
    }

    // MARK: - Targets

    /// How many of each kind of item the trip needs (totals, including the travel outfit),
    /// and the fewest we can get away with when space is tight.
    struct Targets {
        var tops: Int, minTops: Int
        var bottoms: Int
        var layers: Int, minLayers: Int
        var shoes: Int
        var dresses: Int
        /// Sleepwear sets (a top plus pants or shorts).
        var sleepwearSets: Int
        var budget: Double

        init(_ request: TripRequest) {
            let days = request.days
            // With a washing machine, a 4-day rotation covers any length of trip.
            let outfits = request.hasLaundryAccess ? min(days, 4) : min(days, 14)
            let activities = request.activities

            tops = outfits + (activities.contains(.gym) ? min(2, days / 2) : 0)
            minTops = max(1, Int((Double(outfits) / 2).rounded(.up)))
            bottoms = max(1, Int((Double(outfits) / 3).rounded(.up)))
                + (activities.contains(.beach) || activities.contains(.hiking) ? 1 : 0)
                + (activities.contains(.business) || activities.contains(.formalEvent) ? 1 : 0)

            switch request.season {
            case .summer: layers = request.travelMode == .flight ? 1 : 0   // planes are cold
            case .spring, .autumn: layers = 1
            case .winter: layers = 1
            }
            if activities.contains(.business) || activities.contains(.formalEvent) { layers += 1 }
            minLayers = request.season == .winter ? 1 : 0

            var shoes = 1 + (days >= 3 ? 1 : 0)
            for activity in [TripActivity.formalEvent, .gym, .hiking, .beach] where activities.contains(activity) {
                shoes += 1
            }
            self.shoes = min(shoes, request.luggage.maxShoes)
            dresses = activities.contains(.dinners) || activities.contains(.formalEvent) ? 1 : 0
            // One set covers a few nights; a long trip without a washer gets a spare.
            sleepwearSets = request.nights > 4 && !request.hasLaundryAccess ? 2 : 1
            budget = request.luggage.packingSpace - TripPlanner.essentialsVolume(days: days)
        }

        func maximum(for slot: OutfitSlot) -> Int {
            switch slot {
            case .top: tops
            case .bottom: bottoms
            case .outerwear: layers
            case .shoes: shoes
            case .onePiece: dresses
            case .sleepwear: sleepwearSets * 2
            case .accessory: 0
            }
        }

        func minimum(for slot: OutfitSlot) -> Int {
            switch slot {
            case .top: minTops
            case .bottom, .shoes: 1
            case .outerwear: minLayers
            case .onePiece, .sleepwear, .accessory: 0
            }
        }
    }

    // MARK: - Scoring

    /// How well an item suits this trip: right warmth for the season, versatile enough to
    /// mix and match, fits the planned activities, and compact for small bags.
    private static func score(_ item: ClothingItem, _ request: TripRequest) -> Double {
        var score = 0.0
        let range = request.season.warmthRange
        let warmthGap = item.warmth < range.lowerBound ? range.lowerBound - item.warmth
            : item.warmth > range.upperBound ? item.warmth - range.upperBound : 0
        // Outerwear is meant to be warmer than the rest of the outfit.
        score -= Double(warmthGap) * (item.category.slot == .outerwear ? 0.6 : 1.5)

        if item.color.isNeutral { score += 0.8 }
        if item.pattern == .solid { score += 0.5 }
        if item.isFavorite { score += 0.4 }

        let occasions = request.activities.isEmpty ? [Occasion.weekend] : request.activities.map(\.occasion)
        let bestFit = occasions.map { -abs(Double(item.formality.rawValue) - $0.targetFormality) }.max() ?? 0
        score += bestFit * 0.6
        if occasions.allSatisfy({ $0.excludedCategories.contains(item.category) }) { score -= 2 }

        // The tighter the total space, the more bulky pieces cost.
        let capacity = request.luggage.packingSpace
        let spacePenalty: Double = capacity < 20 ? 0.35 : capacity < 60 ? 0.15 : 0
        score -= item.category.packingVolume * spacePenalty
        return score
    }

    /// Comfort for the travel day: relaxed, soft, nothing restrictive. Flights favour a
    /// warm layer and closed shoes; road trips favour light, breathable clothes.
    private static func travelComfort(_ item: ClothingItem, _ request: TripRequest) -> Double {
        if item.category.slot == .outerwear {
            // The layer you wear should suit the weather — and wearing the bulky one saves bag space.
            let range = request.season.warmthRange
            let gap = item.warmth < range.lowerBound ? range.lowerBound - item.warmth
                : item.warmth > range.upperBound ? item.warmth - range.upperBound : 0
            return -Double(gap) * 1.5 + item.category.packingVolume * 0.3 - (item.category == .blazer ? 2 : 0)
        }
        var score = -Double(item.formality.rawValue - 1)
        switch item.category {
        case .tshirt, .sneakers, .sportsShoes, .hoodie, .sweater: score += 1.5
        case .trousers, .jeans: score += 0.8
        case .shorts, .denimShorts, .formalShorts, .sandals:
            score += request.travelMode == .road && request.season == .summer ? 1 : -2
        case .formalShoes, .blazer, .dress, .skirt: score -= 2
        default: break
        }
        if request.travelMode == .road {
            score -= Double(max(0, item.warmth - request.season.warmthRange.lowerBound))
        }
        return score
    }

    // MARK: - Selection

    struct Selection {
        var travel: [ClothingItem] = []
        var packed: [ClothingItem] = []
    }

    /// Turns any proposed selection (the model's, or an empty one) into a complete list
    /// that covers every day, respects the targets and fits the bag.
    private static func normalize(
        _ proposal: Selection,
        available: [ClothingItem],
        scores: [UUID: Double],
        targets: Targets,
        request: TripRequest,
        notes: inout [String]
    ) -> Selection {
        // Clothes far too warm or too light for the season are never added by the rules
        // (layers, shoes and sleepwear are exempt — a jacket is meant to be warmer, boots suit hiking
        // in any season, and you sleep indoors).
        let range = request.season.warmthRange
        let byScore = available
            .filter { [.outerwear, .shoes, .sleepwear].contains($0.category.slot)
                || (range.lowerBound - 2...range.upperBound + 1).contains($0.warmth) }
            .sorted { (scores[$0.id] ?? 0) > (scores[$1.id] ?? 0) }
        func ranked(_ slot: OutfitSlot) -> [ClothingItem] { byScore.filter { $0.category.slot == slot } }

        // 1. Travel outfit: keep at most one item per slot, then fill the gaps with the comfiest picks.
        var travel: [ClothingItem] = []
        for item in proposal.travel where !travel.contains(where: { $0.category.slot == item.category.slot }) {
            travel.append(item)
        }
        func addTravel(_ slot: OutfitSlot) {
            guard !travel.contains(where: { $0.category.slot == slot }),
                  let best = ranked(slot).max(by: { travelComfort($0, request) < travelComfort($1, request) })
            else { return }
            travel.append(best)
        }
        if !travel.contains(where: { $0.category.slot == .onePiece }) {
            addTravel(.top)
            addTravel(.bottom)
        }
        addTravel(.shoes)
        if request.travelMode == .flight && targets.layers > 0 { addTravel(.outerwear) }
        travel.removeAll { [.accessory, .sleepwear].contains($0.category.slot) }

        // 2. Packed items: model's picks first (deduplicated, never the travel outfit).
        var packed: [ClothingItem] = []
        for item in proposal.packed
        where !packed.contains(where: { $0.id == item.id }) && !travel.contains(where: { $0.id == item.id }) {
            packed.append(item)
        }

        // 3. Respect per-slot maximums (travel outfit counts towards the totals).
        func count(_ slot: OutfitSlot) -> Int {
            (travel + packed).count { $0.category.slot == slot }
        }
        for slot in OutfitSlot.allCases {
            while count(slot) > targets.maximum(for: slot),
                  let worst = packed.filter({ $0.category.slot == slot }).min(by: { (scores[$0.id] ?? 0) < (scores[$1.id] ?? 0) }) {
                packed.removeAll { $0.id == worst.id }
            }
        }

        // 4. Fill up to the targets, covering activity needs first.
        func add(_ item: ClothingItem) {
            guard !packed.contains(where: { $0.id == item.id }), !travel.contains(where: { $0.id == item.id }),
                  count(item.category.slot) < targets.maximum(for: item.category.slot)
            else { return }
            packed.append(item)
        }
        for item in activityEssentials(byScore, request) { add(item) }
        for item in sleepwearSets(ranked(.sleepwear), sets: targets.sleepwearSets, season: request.season) { add(item) }
        for slot in [OutfitSlot.top, .bottom, .onePiece, .outerwear, .shoes] {
            for item in ranked(slot) { add(item) }
        }

        // 5. Make it fit. On a flight, wear the bulkiest thing instead of packing it.
        if request.travelMode == .flight, packedVolume(packed) > targets.budget,
           let bulky = packed.filter({ $0.category.slot == .outerwear || $0.category == .boots })
               .max(by: { $0.category.packingVolume < $1.category.packingVolume }) {
            let sameSlot = travel.firstIndex { $0.category.slot == bulky.category.slot }
            let bulkierThanWorn = sameSlot.map { travel[$0].category.packingVolume < bulky.category.packingVolume } ?? true
            if bulkierThanWorn {
                if let sameSlot { packed.append(travel.remove(at: sameSlot)) }
                travel.append(bulky)
                packed.removeAll { $0.id == bulky.id }
                notes.append("Wear your \(bulky.name.lowercased()) on the plane — it's your bulkiest piece and saves bag space.")
            }
        }
        while packedVolume(packed) > targets.budget {
            // Drop the least useful item from a slot that still has more than its minimum.
            let removable = packed.filter { count($0.category.slot) > targets.minimum(for: $0.category.slot) }
            guard let drop = removable.min(by: {
                (scores[$0.id] ?? 0) - $0.category.packingVolume * 0.3 < (scores[$1.id] ?? 0) - $1.category.packingVolume * 0.3
            }) else {
                notes.append("This is a tight fit even at the bare minimum — consider a bigger bag.")
                break
            }
            packed.removeAll { $0.id == drop.id }
        }

        // 6. Explain anything the user should know.
        let topsAndDresses = (travel + packed).count { [.top, .onePiece].contains($0.category.slot) }
        if topsAndDresses < request.days {
            notes.append(request.hasLaundryAccess
                ? "Do a wash halfway through — \(topsAndDresses) tops for \(request.days) days with laundry access."
                : "Plan to re-wear a few things: \(topsAndDresses) tops for \(request.days) days.")
        }
        // A dress stands in for a top + bottom, so only flag those when there are no dresses either.
        let hasDresses = available.contains { $0.category.slot == .onePiece }
        for (slot, label) in [(OutfitSlot.top, "tops"), (.bottom, "bottoms"), (.shoes, "shoes")] {
            let missing = !available.contains { $0.category.slot == slot }
            if missing && (slot == .shoes || !hasDresses) {
                notes.append("You don't have any \(label) available — add some (or bring them back from the laundry) so they can be packed.")
            }
        }

        let order: [OutfitSlot] = [.outerwear, .onePiece, .top, .bottom, .shoes, .sleepwear]
        func sorted(_ items: [ClothingItem]) -> [ClothingItem] {
            items.sorted { (order.firstIndex(of: $0.category.slot) ?? 9) < (order.firstIndex(of: $1.category.slot) ?? 9) }
        }
        return Selection(travel: sorted(travel), packed: sorted(packed))
    }

    /// Pieces specific activities can't do without, best-ranked first.
    private static func activityEssentials(_ ranked: [ClothingItem], _ request: TripRequest) -> [ClothingItem] {
        var picks: [ClothingItem] = []
        func first(_ match: (ClothingItem) -> Bool) {
            if let item = ranked.first(where: { match($0) && !picks.contains($0) }) { picks.append(item) }
        }
        let activities = request.activities
        if activities.contains(.business) || activities.contains(.formalEvent) {
            first { $0.category.slot == .top && $0.formality.rawValue >= Formality.business.rawValue }
            first { $0.category == .trousers }
            first { $0.category == .blazer }
        }
        if activities.contains(.formalEvent) { first { $0.category == .formalShoes } }
        if activities.contains(.dinners) {
            first { [.top, .onePiece].contains($0.category.slot) && $0.formality == .smartCasual }
        }
        if activities.contains(.gym) {
            first { $0.category == .activewear }
            // Proper sports shoes if there are any, otherwise everyday sneakers.
            if ranked.contains(where: { $0.category == .sportsShoes }) {
                first { $0.category == .sportsShoes }
            } else {
                first { $0.category == .sneakers }
            }
        }
        if activities.contains(.hiking) {
            first { [.boots, .sportsShoes, .sneakers].contains($0.category) }
        }
        if activities.contains(.beach) {
            first { $0.category == .shorts || $0.category == .denimShorts }
            first { $0.category == .sandals }
        }
        return picks
    }

    /// Matching sleepwear: a sleep T-shirt plus shorts in summer, pants otherwise
    /// (falling back to whichever bottom exists).
    private static func sleepwearSets(_ ranked: [ClothingItem], sets: Int, season: TripSeason) -> [ClothingItem] {
        let preferredBottoms: [ClothingCategory] = season == .summer
            ? [.sleepShorts, .sleepPants]
            : [.sleepPants, .sleepShorts]
        var picks: [ClothingItem] = []
        for _ in 0..<sets {
            if let top = ranked.first(where: { $0.category == .sleepTop && !picks.contains($0) }) {
                picks.append(top)
            }
            for category in preferredBottoms {
                if let bottom = ranked.first(where: { $0.category == category && !picks.contains($0) }) {
                    picks.append(bottom)
                    break
                }
            }
        }
        return picks
    }

    // MARK: - Apple Intelligence input

    private static func shortlist(_ available: [ClothingItem], scores: [UUID: Double])
        -> [(candidate: PackingCandidate, item: ClothingItem)] {
        // Keep the prompt small: the best few of each kind.
        let perSlot: [OutfitSlot: Int] = [.top: 14, .bottom: 8, .onePiece: 4, .outerwear: 6, .shoes: 6, .sleepwear: 4]
        var picked: [ClothingItem] = []
        for (slot, limit) in perSlot {
            picked += available.filter { $0.category.slot == slot }
                .sorted { (scores[$0.id] ?? 0) > (scores[$1.id] ?? 0) }
                .prefix(limit)
        }
        return picked.enumerated().map { index, item in
            (PackingCandidate(
                shortID: "i\(index + 1)",
                name: item.name,
                category: item.category.displayName,
                color: item.color.displayName,
                pattern: item.pattern.displayName,
                formality: item.formality.rawValue,
                warmth: item.warmth,
                size: item.category.packingVolume
            ), item)
        }
    }

    private static func summary(_ request: TripRequest, targets: Targets) -> String {
        let activities = request.activities.isEmpty ? "general sightseeing"
            : request.activities.map(\.title).sorted().joined(separator: ", ")
        return """
        Trip: \(request.name), \(request.days) days (\(request.nights) nights), \(request.season.title.lowercased()).
        Travelling by \(request.travelMode == .flight ? "plane" : "car") with: \(request.luggage.ordered.map { "\($0.title(for: request.travelMode).lowercased()) (\($0.subtitle.lowercased()))" }.joined(separator: "; ")).
        Activities: \(activities).
        Laundry at the destination: \(request.hasLaundryAccess ? "yes" : "no").
        Targets including the travel outfit: about \(targets.tops) tops, \(targets.bottoms) bottoms, \(targets.layers) layers, \(targets.shoes) pairs of shoes, \(targets.sleepwearSets) sleepwear set(s) (sleep top + sleep pants or shorts; never worn while travelling).
        Bag space for packed clothes: \(Int(targets.budget)) size units (add up the size of packed items; worn items don't count).
        """
    }

    // MARK: - Essentials

    private static func essentials(for request: TripRequest, packsSleepwear: Bool) -> [String] {
        let days = request.days
        let underwear = request.hasLaundryAccess ? min(days, 5) : min(days + 1, 15)
        var list = ["Underwear × \(underwear)", "Socks × \(underwear)"]
        // Only a generic reminder when no sleepwear from the wardrobe made it into the bag.
        if !packsSleepwear { list.append("Sleepwear") }
        list += ["Toiletries", "Phone charger"]
        switch request.travelMode {
        case .flight:
            list.append("Passport / ID & boarding pass")
            // Big liquids can ride in a checked bag; otherwise they're limited to the cabin.
            if !request.luggage.contains(.checked) { list.append("Liquids under 100 ml in a clear bag") }
        case .road:
            list += ["Driving licence", "Snacks & water", "Sunglasses"]
        }
        if request.season == .summer || request.activities.contains(.beach) { list.append("Sunscreen") }
        if request.activities.contains(.beach) { list.append("Swimwear") }
        if request.season == .winter { list.append("Gloves & beanie") }
        if request.activities.contains(.hiking) { list.append("Water bottle") }
        if days >= 4 && !request.hasLaundryAccess { list.append("Laundry bag for worn clothes") }
        return list
    }
}
