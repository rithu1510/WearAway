import Foundation
import SwiftData

// MARK: - Trip options

nonisolated enum TripSeason: String, Codable, CaseIterable, Identifiable {
    case spring, summer, autumn, winter

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    var symbolName: String {
        switch self {
        case .spring: "leaf.fill"
        case .summer: "sun.max.fill"
        case .autumn: "wind"
        case .winter: "snowflake"
        }
    }

    /// Comfortable warmth range on the 1 (very light) … 5 (heavy winter) scale.
    var warmthRange: ClosedRange<Int> {
        switch self {
        case .summer: 1...2
        case .spring: 2...3
        case .autumn: 2...4
        case .winter: 3...5
        }
    }

    /// Northern-hemisphere guess from the travel date; the user can change it.
    static func likely(for date: Date, calendar: Calendar = .current) -> TripSeason {
        switch calendar.component(.month, from: date) {
        case 3...5: .spring
        case 6...8: .summer
        case 9...11: .autumn
        default: .winter
        }
    }
}

nonisolated enum TravelMode: String, Codable, CaseIterable, Identifiable {
    case road, flight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .road: "Road trip"
        case .flight: "Flight"
        }
    }

    var symbolName: String {
        switch self {
        case .road: "car.fill"
        case .flight: "airplane"
        }
    }
}

nonisolated enum LuggageSize: String, Codable, CaseIterable, Identifiable {
    case personalItem, carryOn, checked

    var id: String { rawValue }

    func title(for mode: TravelMode) -> String {
        switch self {
        case .personalItem: "Personal bag"
        case .carryOn: mode == .flight ? "Carry-on" : "Cabin-size bag"
        case .checked: mode == .flight ? "Checked bag" : "Large suitcase"
        }
    }

    var subtitle: String {
        switch self {
        case .personalItem: "Backpack or tote — fits under a seat"
        case .carryOn: "Small wheelie case, about 7–10 kg"
        case .checked: "Full-size suitcase, about 23 kg"
        }
    }

    var symbolName: String {
        switch self {
        case .personalItem: "backpack.fill"
        case .carryOn: "suitcase.rolling.fill"
        case .checked: "suitcase.fill"
        }
    }

    /// Rough packing space in "folded T-shirt" units (see `ClothingCategory.packingVolume`).
    var capacity: Double {
        switch self {
        case .personalItem: 14
        case .carryOn: 36
        case .checked: 90
        }
    }

    /// Most pairs of shoes that sensibly fit, including the pair worn while travelling.
    var maxShoes: Int {
        switch self {
        case .personalItem: 2
        case .carryOn: 3
        case .checked: 4
        }
    }
}

/// A trip can use several bags at once — say a checked suitcase plus a carry-on and a backpack.
extension Set where Element == LuggageSize {
    /// Biggest bag first.
    var ordered: [LuggageSize] {
        [LuggageSize.checked, .carryOn, .personalItem].filter(contains)
    }

    /// Combined packing space. (Not `capacity` — `Set` already has one, meaning storage.)
    var packingSpace: Double { map(\.capacity).reduce(0, +) }

    /// Shoes are bulky: the biggest bag sets the limit, and each extra bag fits one more pair.
    var maxShoes: Int {
        guard let biggest = map(\.maxShoes).max() else { return 1 }
        return Swift.min(biggest + count - 1, 5)
    }

    func title(for mode: TravelMode) -> String {
        ordered.map { $0.title(for: mode) }.joined(separator: " + ")
    }
}

/// What the traveller plans to do; each maps to a dress code the packer has to cover.
nonisolated enum TripActivity: String, Codable, CaseIterable, Identifiable {
    case sightseeing, business, dinners, formalEvent, beach, hiking, gym

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sightseeing: "Sightseeing"
        case .business: "Work meetings"
        case .dinners: "Dinners out"
        case .formalEvent: "Formal event"
        case .beach: "Beach & pool"
        case .hiking: "Hiking"
        case .gym: "Gym & sports"
        }
    }

    var symbolName: String {
        switch self {
        case .sightseeing: "camera.fill"
        case .business: "briefcase.fill"
        case .dinners: "fork.knife"
        case .formalEvent: "sparkles"
        case .beach: "beach.umbrella.fill"
        case .hiking: "figure.hiking"
        case .gym: "dumbbell.fill"
        }
    }

    var occasion: Occasion {
        switch self {
        case .sightseeing: .weekend
        case .business: .work
        case .dinners: .date
        case .formalEvent: .formal
        case .beach, .hiking: .outdoors
        case .gym: .active
        }
    }
}

// MARK: - Persistent model

/// A planned trip and its packing list. Clothing is referenced by `ClothingItem.id`
/// so edits to an item's tags show up in the list.
@Model
final class Trip {
    var id: UUID
    var name: String
    var startDate: Date
    var nights: Int
    var seasonRaw: String
    var travelModeRaw: String
    /// The biggest bag. Kept so trips saved before multi-bag support still open.
    var luggageRaw: String
    /// Every bag on the trip.
    var luggageRaws: [String] = []
    var activityRaws: [String]
    var hasLaundryAccess: Bool
    var dateCreated: Date

    // The generated plan.
    var travelOutfitIDs: [UUID] = []
    var packItemIDs: [UUID] = []
    var essentials: [String] = []
    var tips: [String] = []
    var plannedWithAppleIntelligence: Bool = false

    // Checklist progress.
    var packedItemIDs: [UUID] = []
    var packedEssentials: [String] = []

    init(name: String, startDate: Date, nights: Int, season: TripSeason, travelMode: TravelMode,
         luggage: Set<LuggageSize>, activities: Set<TripActivity>, hasLaundryAccess: Bool) {
        self.id = UUID()
        self.name = name
        self.startDate = startDate
        self.nights = nights
        self.seasonRaw = season.rawValue
        self.travelModeRaw = travelMode.rawValue
        self.luggageRaw = (luggage.ordered.first ?? .carryOn).rawValue
        self.luggageRaws = luggage.ordered.map(\.rawValue)
        self.activityRaws = activities.map(\.rawValue).sorted()
        self.hasLaundryAccess = hasLaundryAccess
        self.dateCreated = .now
    }

    var season: TripSeason { TripSeason(rawValue: seasonRaw) ?? .summer }
    var travelMode: TravelMode { TravelMode(rawValue: travelModeRaw) ?? .flight }
    var luggage: Set<LuggageSize> {
        let bags = Set(luggageRaws.compactMap(LuggageSize.init(rawValue:)))
        return bags.isEmpty ? [LuggageSize(rawValue: luggageRaw) ?? .carryOn] : bags
    }
    var activities: Set<TripActivity> { Set(activityRaws.compactMap(TripActivity.init(rawValue:))) }

    /// Days of wearing clothes, counting the travel day.
    var days: Int { nights + 1 }

    var request: TripRequest {
        TripRequest(name: name, nights: nights, season: season, travelMode: travelMode,
                    luggage: luggage, activities: activities, hasLaundryAccess: hasLaundryAccess)
    }

    func apply(_ plan: PackingPlan) {
        travelOutfitIDs = plan.travelOutfit.map(\.id)
        packItemIDs = plan.packed.map(\.id)
        essentials = plan.essentials
        tips = plan.tips
        plannedWithAppleIntelligence = plan.usedAppleIntelligence
        packedItemIDs = []
        packedEssentials = []
    }
}
