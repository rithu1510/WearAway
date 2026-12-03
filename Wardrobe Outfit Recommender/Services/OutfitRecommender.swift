import Foundation

/// What the user is dressing for. Picked automatically from the time of day,
/// but the user can switch it on the home screen.
enum Occasion: String, CaseIterable, Identifiable {
    case work, evening, weekend

    var id: String { rawValue }

    var title: String {
        switch self {
        case .work: "Work"
        case .evening: "Evening"
        case .weekend: "Weekend"
        }
    }

    var subtitle: String {
        switch self {
        case .work: "9–5 workday · Business casual"
        case .evening: "After 5 · Casual"
        case .weekend: "Weekend · Relaxed"
        }
    }

    var symbolName: String {
        switch self {
        case .work: "briefcase.fill"
        case .evening: "moon.stars.fill"
        case .weekend: "sun.max.fill"
        }
    }

    /// Ideal average formality on the 1 (casual) … 4 (formal) scale.
    var targetFormality: Double {
        switch self {
        case .work: 2.6       // between smart casual and business
        case .evening: 1.6
        case .weekend: 1.3
        }
    }

    /// Items that never fit this occasion.
    var excludedCategories: Set<ClothingCategory> {
        switch self {
        case .work: [.activewear, .shorts, .sandals, .hoodie]
        case .evening: [.activewear]
        case .weekend: []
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

/// Rule-based outfit scorer. Scores every top + bottom (or dress) + shoes (+ layer for work)
/// combination on dress code, colour harmony, patterns and rotation, and returns the best few.
enum OutfitRecommender {

    static func recommend(
        from wardrobe: [ClothingItem],
        for occasion: Occasion,
        now: Date = .now,
        count: Int = 3
    ) -> [OutfitSuggestion] {
        let allowed = wardrobe.filter { !occasion.excludedCategories.contains($0.category) }

        // Shortlist the best-fitting items per slot so the combinations stay small.
        func shortlist(_ slot: OutfitSlot, where extra: (ClothingItem) -> Bool = { _ in true }) -> [ClothingItem] {
            allowed
                .filter { $0.category.slot == slot && extra($0) }
                .sorted { itemScore($0, occasion, now) > itemScore($1, occasion, now) }
                .prefix(8)
                .map { $0 }
        }

        let tops = shortlist(.top)
        let bottoms = shortlist(.bottom)
        let dresses = shortlist(.onePiece)
        let shoes = shortlist(.shoes)
        // Only offer a layer for work, where a blazer or jacket lifts a casual top.
        let layers: [ClothingItem?] = occasion == .work
            ? [nil] + shortlist(.outerwear) { $0.category == .blazer || $0.category == .jacket }
            : [nil]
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
                    score(&outfit, occasion, now)
                    candidates.append(outfit)
                }
            }
        }
        candidates.sort { $0.score > $1.score }

        // Pick the best, then alternatives that change the top/bottom/dress, not just the shoes.
        var picked: [OutfitSuggestion] = []
        for candidate in candidates where picked.count < count {
            let base = Set([candidate.top?.id, candidate.bottom?.id, candidate.onePiece?.id].compactMap { $0 })
            let isDistinct = picked.allSatisfy { other in
                base != Set([other.top?.id, other.bottom?.id, other.onePiece?.id].compactMap { $0 })
            }
            if isDistinct { picked.append(candidate) }
        }
        // Small wardrobes: relax the variety rule rather than show fewer options.
        for candidate in candidates where picked.count < count {
            if !picked.contains(where: { $0.items.map(\.id) == candidate.items.map(\.id) }) {
                picked.append(candidate)
            }
        }
        return picked
    }

    // MARK: - Per-item score

    /// Bold prints read as more casual than the garment type suggests
    /// (a flannel shirt is not office wear the way a plain shirt is).
    private static func effectiveFormality(_ item: ClothingItem) -> Double {
        let casualPatterns: Set<ClothingPattern> = [.plaid, .graphic, .floral, .polkaDot]
        let base = Double(item.formality.rawValue)
        return casualPatterns.contains(item.pattern) ? max(1, base - 1) : base
    }

    private static func itemScore(_ item: ClothingItem, _ occasion: Occasion, _ now: Date) -> Double {
        var score = -abs(effectiveFormality(item) - occasion.targetFormality) * 2
        score += freshness(item, now)
        if item.isFavorite { score += 0.5 }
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

    private static func score(_ outfit: inout OutfitSuggestion, _ occasion: Occasion, _ now: Date) {
        let items = outfit.items
        var score = items.map { itemScore($0, occasion, now) }.reduce(0, +) / Double(max(items.count, 1))
        var reasons: [String] = []

        // Dress code.
        let avgFormality = items.map(effectiveFormality).reduce(0, +) / Double(max(items.count, 1))
        score -= abs(avgFormality - occasion.targetFormality) * (occasion == .work ? 3 : 1.5)
        reasons.append(dressCodeReason(outfit, occasion))

        if let layer = outfit.layer, let top = outfit.top {
            if top.formality.rawValue <= Formality.smartCasual.rawValue {
                score += 1
                reasons.append("The \(layer.name.lowercased()) smartens up the \(top.name.lowercased()) for the office.")
            } else {
                score -= 0.8   // an extra layer over an already-smart top adds nothing without weather info
            }
        }

        if outfit.shoes == nil {
            score -= 1
            reasons.append("Add some shoes to your wardrobe to complete this look.")
        }

        // Colours.
        let colorResult = colorHarmony(outfit, occasion)
        score += colorResult.score
        reasons.append(contentsOf: colorResult.reasons)

        // Patterns: one statement piece at most.
        let patterned = items.filter { $0.pattern != .solid }
        if patterned.count >= 2 {
            score -= 2.5
        } else if let piece = patterned.first {
            if occasion != .work { score += 0.5 }   // a bold print is a plus after hours, not at the office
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
        // Denim behaves like a neutral — blue jeans go with almost anything.
        let accents = Set(items.filter { !$0.color.isNeutral && $0.category != .jeans }.map(\.color))

        // At work, understated neutrals win; after hours, a pop of colour is the better look.
        switch accents.count {
        case 0:
            score += occasion == .work ? 2 : 1
            reasons.append(occasion == .work
                           ? "Neutral colours keep it polished and office-appropriate."
                           : "All neutral colours — clean, easy and hard to get wrong.")
        case 1:
            score += occasion == .work ? 1 : 2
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
