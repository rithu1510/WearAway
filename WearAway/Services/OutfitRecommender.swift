import Foundation

/// What the user is dressing for. Picked automatically from the time of day,
/// but the user can switch it on the home screen or describe their outing.
enum Occasion: String, CaseIterable, Identifiable {
    case work, evening, weekend, date, party, formal, active, outdoors

    var id: String { rawValue }

    var title: String {
        switch self {
        case .work: "Work"
        case .evening: "Evening"
        case .weekend: "Weekend"
        case .date: "Date"
        case .party: "Party"
        case .formal: "Formal event"
        case .active: "Gym & sports"
        case .outdoors: "Outdoors"
        }
    }

    var subtitle: String {
        switch self {
        case .work: "9–5 workday · Business casual"
        case .evening: "After 5 · Casual"
        case .weekend: "Weekend · Relaxed"
        case .date: "Date night · Smart casual"
        case .party: "Party · Fun and dressed up"
        case .formal: "Wedding, interview · Formal"
        case .active: "Workout · Sporty"
        case .outdoors: "Hike, beach, park · Comfortable"
        }
    }

    var symbolName: String {
        switch self {
        case .work: "briefcase.fill"
        case .evening: "moon.stars.fill"
        case .weekend: "sun.max.fill"
        case .date: "heart.fill"
        case .party: "party.popper.fill"
        case .formal: "sparkles"
        case .active: "figure.run"
        case .outdoors: "figure.hiking"
        }
    }

    /// Ideal average formality on the 1 (casual) … 4 (formal) scale.
    var targetFormality: Double {
        switch self {
        case .work: 2.6       // between smart casual and business
        case .evening: 1.6
        case .weekend: 1.3
        case .date: 2.2
        case .party: 2.0
        case .formal: 3.5
        case .active: 1.0
        case .outdoors: 1.2
        }
    }

    /// Items that never fit this occasion. (Sleepwear has its own slot and is never offered.)
    var excludedCategories: Set<ClothingCategory> {
        switch self {
        case .work: [.activewear, .shorts, .denimShorts, .formalShorts, .sandals, .hoodie, .sportsShoes]
        case .evening: [.activewear, .sportsShoes]
        case .weekend: []
        case .date: [.activewear, .hoodie, .sportsShoes]
        case .party: [.activewear, .sportsShoes]
        case .formal: [.activewear, .shorts, .denimShorts, .formalShorts, .sandals, .hoodie, .tshirt,
                       .sneakers, .sportsShoes]
        case .active: [.blazer, .formalShoes, .dress, .skirt, .denimShorts, .formalShorts]
        case .outdoors: [.blazer, .formalShoes]
        }
    }

    /// Occasions with a real dress code: formality matters more, neutrals are safer,
    /// and a blazer or jacket over a casual top helps.
    var hasDressCode: Bool {
        self == .work || self == .formal
    }

    /// Words that point to this occasion when the user describes their outing.
    /// Matched against the start of each typed word, so "run" also matches "running".
    private var keywords: [String] {
        switch self {
        case .work: ["work", "office", "meeting", "job", "client", "conference"]
        case .evening: ["evening", "dinner", "drink", "bar", "movie", "cinema", "hangout", "friends"]
        case .weekend: ["weekend", "brunch", "errand", "shopping", "casual", "chill", "relax", "home", "lunch"]
        case .date: ["date", "romantic", "anniversary", "valentine"]
        case .party: ["party", "club", "birthday", "concert", "celebrat", "festival", "night out"]
        case .formal: ["wedding", "interview", "formal", "ceremony", "gala", "funeral", "graduation", "presentation", "church", "temple"]
        case .active: ["gym", "workout", "run", "jog", "sport", "yoga", "tennis", "football", "soccer", "cricket", "basketball", "training", "exercise"]
        case .outdoors: ["hike", "hiking", "beach", "park", "picnic", "trip", "travel", "outdoor", "camp", "walk", "bbq", "barbecue", "zoo"]
        }
    }

    /// Most specific occasions first, so "workout" picks gym rather than work.
    private static let matchOrder: [Occasion] = [.formal, .date, .party, .active, .outdoors, .work, .evening, .weekend]

    /// Best guess at the occasion for a free-text outing like "dinner date on Friday",
    /// or nil when nothing in the text is recognised.
    static func matching(_ text: String) -> Occasion? {
        let lowered = text.lowercased()
        let words = lowered.split { !$0.isLetter }.map(String.init)
        return matchOrder.first { occasion in
            occasion.keywords.contains { keyword in
                keyword.contains(" ")
                    ? lowered.contains(keyword)
                    : words.contains { $0.hasPrefix(keyword) }
            }
        }
    }

    /// Weekdays before 5 pm → work (that includes getting dressed in the morning),
    /// weekdays after 5 pm → evening, Saturday/Sunday → weekend.
    static func current(at date: Date = .now, calendar: Calendar = .current) -> Occasion {
        if calendar.isDateInWeekend(date) { return .weekend }
        return calendar.component(.hour, from: date) < 17 ? .work : .evening
    }
}

/// One complete outfit plus the human-readable reasons it was picked.
struct OutfitSuggestion: Identifiable {
    let id = UUID()
    var layer: ClothingItem?
    var top: ClothingItem?
    var bottom: ClothingItem?
    var onePiece: ClothingItem?
    var shoes: ClothingItem?
    var score: Double
    var reasons: [String]

    /// Items in head-to-toe order.
    var items: [ClothingItem] {
        [layer, onePiece, top, bottom, shoes].compactMap { $0 }
    }
}

/// An outfit the user said "not for me" to. The exact combination is strongly avoided,
/// and the colour pairing is gently avoided in other combinations too.
struct OutfitDislike: Equatable {
    /// The outfit's base: top + bottom, or the dress.
    var itemIDs: Set<UUID>
    /// Upper + lower colours, e.g. [navy, black].
    var colors: Set<ClothingColor>

    init(itemIDs: Set<UUID>, colors: Set<ClothingColor>) {
        self.itemIDs = itemIDs
        self.colors = colors
    }

    init(_ outfit: OutfitSuggestion) {
        self.init(itemIDs: OutfitRecommender.baseIDs(outfit), colors: OutfitRecommender.colorPair(outfit))
    }
}

/// Rule-based outfit scorer. Scores every top + bottom (or dress) combination — plus shoes when
/// the wardrobe has any, and a layer when there's a dress code or it's cold — on dress code,
/// weather, colour harmony, patterns, rotation and past dislikes, and returns the best few.
enum OutfitRecommender {

    /// Everything that shapes today's pick besides the clothes themselves.
    struct Context {
        var occasion: Occasion
        var now: Date
        var weather: WeatherContext?
        var dislikes: [OutfitDislike]
    }

    static func recommend(
        from wardrobe: [ClothingItem],
        for occasion: Occasion,
        weather: WeatherContext? = nil,
        dislikes: [OutfitDislike] = [],
        now: Date = .now,
        count: Int = 3
    ) -> [OutfitSuggestion] {
        let context = Context(occasion: occasion, now: now, weather: weather, dislikes: dislikes)
        let allowed = wardrobe.filter { !$0.isInLaundry && !occasion.excludedCategories.contains($0.category) }

        // Shortlist the best-fitting items per slot so the combinations stay small.
        func shortlist(_ slot: OutfitSlot, where extra: (ClothingItem) -> Bool = { _ in true }) -> [ClothingItem] {
            allowed
                .filter { $0.category.slot == slot && extra($0) }
                .sorted { itemScore($0, context) > itemScore($1, context) }
                .prefix(8)
                .map { $0 }
        }

        let tops = shortlist(.top)
        let bottoms = shortlist(.bottom)
        let dresses = shortlist(.onePiece)
        let shoes = shortlist(.shoes)
        // Offer a layer when there's a dress code (a blazer lifts a casual top) or when it's cold.
        let needsLayer = weather?.needsLayer ?? false
        var layerCategories: Set<ClothingCategory> = []
        if occasion.hasDressCode { layerCategories.formUnion([.blazer, .jacket]) }
        if needsLayer { layerCategories.formUnion([.jacket, .coat]) }
        let layers: [ClothingItem?] = layerCategories.isEmpty
            ? [nil]
            : [nil] + shortlist(.outerwear) { layerCategories.contains($0.category) }
        // Shoes are optional: a top and bottom alone is a complete outfit.
        let shoeOptions: [ClothingItem?] = shoes.isEmpty ? [nil] : shoes

        var bases: [(top: ClothingItem?, bottom: ClothingItem?, onePiece: ClothingItem?)] = []
        for top in tops { for bottom in bottoms { bases.append((top, bottom, nil)) } }
        for dress in dresses { bases.append((nil, nil, dress)) }

        var candidates: [OutfitSuggestion] = []
        for base in bases {
            for shoe in shoeOptions {
                for layer in layers {
                    var outfit = OutfitSuggestion(layer: layer, top: base.top, bottom: base.bottom,
                                                  onePiece: base.onePiece, shoes: shoe, score: 0, reasons: [])
                    score(&outfit, context)
                    candidates.append(outfit)
                }
            }
        }
        candidates.sort { $0.score > $1.score }

        // Pick the best, then alternatives that change the top/bottom/dress, not just the shoes.
        var picked: [OutfitSuggestion] = []
        for candidate in candidates where picked.count < count {
            let base = baseIDs(candidate)
            if picked.allSatisfy({ baseIDs($0) != base }) { picked.append(candidate) }
        }
        // Small wardrobes: relax the variety rule rather than show fewer options.
        for candidate in candidates where picked.count < count {
            if !picked.contains(where: { $0.items.map(\.id) == candidate.items.map(\.id) }) {
                picked.append(candidate)
            }
        }
        return picked
    }

    /// The outfit's base pieces: top + bottom, or the dress. Shoes and layers are extras.
    static func baseIDs(_ outfit: OutfitSuggestion) -> Set<UUID> {
        Set([outfit.top?.id, outfit.bottom?.id, outfit.onePiece?.id].compactMap { $0 })
    }

    /// The colour pairing people notice first: upper body against lower body (or shoes, with a dress).
    static func colorPair(_ outfit: OutfitSuggestion) -> Set<ClothingColor> {
        Set([(outfit.onePiece ?? outfit.top)?.color, (outfit.bottom ?? outfit.shoes)?.color].compactMap { $0 })
    }

    // MARK: - Per-item score

    /// Bold prints read as more casual than the garment type suggests
    /// (a flannel shirt is not office wear the way a plain shirt is).
    private static func effectiveFormality(_ item: ClothingItem) -> Double {
        let casualPatterns: Set<ClothingPattern> = [.plaid, .graphic, .floral, .polkaDot]
        let base = Double(item.formality.rawValue)
        return casualPatterns.contains(item.pattern) ? max(1, base - 1) : base
    }

    private static func itemScore(_ item: ClothingItem, _ context: Context) -> Double {
        var score = -abs(effectiveFormality(item) - context.occasion.targetFormality) * 2
        score += freshness(item, context.now)
        if item.isFavorite { score += 0.5 }

        // Workouts want proper sports shoes; elsewhere they look like gym kit.
        if item.category == .sportsShoes {
            score += context.occasion == .active || context.occasion == .outdoors ? 1.5 : -1
        } else if item.category == .sneakers && context.occasion == .active {
            score -= 0.5
        }

        if let weather = context.weather {
            if item.category.slot == .outerwear {
                // A layer should be a notch warmer than the rest of the outfit.
                score -= abs(Double(item.warmth) - (weather.targetWarmth + 0.5)) * 0.6
            } else {
                score -= abs(Double(item.warmth) - weather.targetWarmth) * 0.8
            }
            if weather.isRainLikely {
                // Open shoes and light, short pieces are miserable in the rain.
                if item.category == .sandals { score -= 4 }
                if item.category.isShorts { score -= 2 }
                if item.warmth <= 1 && [.bottom, .onePiece].contains(item.category.slot) { score -= 1 }
            }
        }
        return score
    }

    /// Never repeat yesterday; gently rotate in things that haven't been worn lately.
    private static func freshness(_ item: ClothingItem, _ now: Date) -> Double {
        guard let lastWorn = item.lastWornDate else { return 1 }
        let days = now.timeIntervalSince(lastWorn) / 86_400
        if days < 1.5 { return -6 }
        if days < 3 { return -2 }
        return min(days, 14) / 14
    }

    // MARK: - Whole-outfit score

    private static func score(_ outfit: inout OutfitSuggestion, _ context: Context) {
        let occasion = context.occasion
        let now = context.now
        let items = outfit.items
        var score = items.map { itemScore($0, context) }.reduce(0, +) / Double(max(items.count, 1))
        var reasons: [String] = []

        // Dress code.
        let avgFormality = items.map(effectiveFormality).reduce(0, +) / Double(max(items.count, 1))
        score -= abs(avgFormality - occasion.targetFormality) * (occasion.hasDressCode ? 3 : 1.5)
        reasons.append(dressCodeReason(outfit, occasion))

        // Weather.
        let weather = context.weather
        let degrees = weather.map { "\(Int($0.temperatureF.rounded()))°F" } ?? ""
        if let weather, weather.needsLayer {
            if let layer = outfit.layer {
                score += 1.5
                reasons.append("It's \(degrees) — the \(layer.name.lowercased()) keeps you warm.")
            } else {
                score -= 2
            }
        } else if let layer = outfit.layer, let top = outfit.top {
            if weather?.isHot == true {
                score -= 3   // nobody wants a jacket in the heat
            } else if top.formality.rawValue <= Formality.smartCasual.rawValue {
                score += 1
                reasons.append("The \(layer.name.lowercased()) smartens up the \(top.name.lowercased()).")
            } else {
                score -= 0.8   // an extra layer over an already-smart top adds nothing in mild weather
            }
        }
        if let weather {
            if weather.isHot {
                reasons.append("Light, breathable pieces for a hot \(degrees) day.")
            }
            if weather.isRainLikely, let shoes = outfit.shoes, shoes.category != .sandals {
                reasons.append("Rain is likely — the \(shoes.name.lowercased()) keep your feet dry.")
            }
        }

        // Past dislikes: avoid the exact combination, and go easy on the same colour pairing.
        let base = baseIDs(outfit)
        let pair = colorPair(outfit)
        if context.dislikes.contains(where: { $0.itemIDs == base }) {
            score -= 6
        }
        let colourDislikes = context.dislikes.count { $0.colors == pair && $0.itemIDs != base }
        score -= Double(min(colourDislikes, 2)) * 1.5

        // Colours.
        let colorResult = colorHarmony(outfit, occasion)
        score += colorResult.score
        reasons.append(contentsOf: colorResult.reasons)

        // Patterns: one statement piece at most.
        let patterned = items.filter { $0.pattern != .solid }
        if patterned.count >= 2 {
            score -= 2.5
        } else if let piece = patterned.first {
            if !occasion.hasDressCode { score += 0.5 }   // a bold print is a plus after hours, not at the office
            reasons.append("The \(piece.pattern.displayName.lowercased()) \(piece.category.displayName.lowercased()) is the statement piece — everything else stays plain.")
        }

        // Rotation.
        // Only call out never-worn items that have been sitting in the wardrobe for a while.
        if let fresh = items.first(where: { $0.timesWorn == 0 && now.timeIntervalSince($0.dateAdded) > 7 * 86_400 }) {
            reasons.append("Your \(fresh.name.lowercased()) hasn't had an outing yet.")
        } else if let stale = items.first(where: { ($0.lastWornDate.map { now.timeIntervalSince($0) / 86_400 } ?? 0) >= 7 }) {
            reasons.append("You haven't worn your \(stale.name.lowercased()) in over a week.")
        }

        outfit.score = score
        outfit.reasons = reasons
    }

    private static func dressCodeReason(_ outfit: OutfitSuggestion, _ occasion: Occasion) -> String {
        let pieces = [outfit.onePiece, outfit.top, outfit.bottom].compactMap { $0?.name.lowercased() }
        let what = pieces.joined(separator: " with ")
        switch occasion {
        case .work: return "Business casual for your 9–5: \(what)."
        case .evening: return "Relaxed for after work: \(what)."
        case .weekend: return "Easy weekend look: \(what)."
        case .date: return "Put-together but relaxed for your date: \(what)."
        case .party: return "Ready to have fun: \(what)."
        case .formal: return "Sharp and formal for the occasion: \(what)."
        case .active: return "Easy to move in: \(what)."
        case .outdoors: return "Comfortable for being outside: \(what)."
        }
    }

    // MARK: - Colour harmony

    /// Pairs that reliably look good together.
    private static let classicPairs: [Set<ClothingColor>] = [
        [.navy, .white], [.navy, .beige], [.navy, .gray], [.navy, .blue], [.blue, .beige], [.blue, .white],
        [.black, .white], [.gray, .white], [.gray, .black], [.brown, .beige], [.brown, .blue],
        [.green, .beige], [.green, .navy], [.white, .beige], [.red, .navy], [.red, .black]
    ]

    /// Pairs that tend to fight each other.
    private static let clashPairs: [Set<ClothingColor>] = [
        [.red, .green], [.red, .pink], [.red, .orange], [.orange, .pink], [.purple, .orange],
        [.green, .purple], [.brown, .black], [.navy, .black]
    ]

    private static func colorHarmony(_ outfit: OutfitSuggestion, _ occasion: Occasion) -> (score: Double, reasons: [String]) {
        var score = 0.0
        var reasons: [String] = []
        let items = outfit.items
        // Denim behaves like a neutral — blue jeans (and jean shorts) go with almost anything.
        let accents = Set(items.filter { !$0.color.isNeutral && ![.jeans, .denimShorts].contains($0.category) }.map(\.color))

        // With a dress code, understated neutrals win; otherwise a pop of colour is the better look.
        switch accents.count {
        case 0:
            score += occasion.hasDressCode ? 2 : 1
            reasons.append(occasion.hasDressCode
                           ? "Neutral colours keep it polished and appropriate."
                           : "All neutral colours — clean, easy and hard to get wrong.")
        case 1:
            score += occasion.hasDressCode ? 1 : 2
            reasons.append("One pop of \(accents.first!.displayName.lowercased()) against neutrals keeps it balanced.")
        case 2:
            score -= clashPairs.contains(accents) ? 3 : 0.5
        default:
            score -= 3   // three or more bright colours is too busy
        }

        // The top/bottom pairing matters most visually.
        let upper = outfit.onePiece ?? outfit.top
        if let upper, let lower = outfit.bottom ?? outfit.shoes {
            let pair: Set<ClothingColor> = [upper.color, lower.color]
            if upper.color == lower.color && upper.color != .black {
                score -= 1   // same colour top and bottom looks like a uniform
            } else if classicPairs.contains(pair) {
                score += 1.5
                reasons.append("\(upper.color.displayName) and \(lower.color.displayName.lowercased()) is a classic combination.")
            } else if clashPairs.contains(pair) {
                score -= 2
            }
        }

        // Shoes shouldn't clash with the trousers.
        if let shoes = outfit.shoes, let bottom = outfit.bottom,
           clashPairs.contains([shoes.color, bottom.color]) {
            score -= 1
        }

        return (score, reasons)
    }
}
