import Foundation
import SwiftData
import SwiftUI

// MARK: - Tag vocabularies

/// Where an item sits in an outfit. The recommender fills one item per slot.
/// Sleepwear has its own slot so it never ends up in a daytime outfit.
nonisolated enum OutfitSlot: String, Codable, CaseIterable {
    case top, bottom, onePiece, outerwear, shoes, sleepwear, accessory
}

/// Raw values are persisted — add new cases freely, but never rename existing ones.
nonisolated enum ClothingCategory: String, Codable, CaseIterable, Identifiable {
    case tshirt, shirt, sweater, hoodie, jacket, coat, blazer
    case dress, skirt, jeans, trousers, shorts, denimShorts, formalShorts, activewear
    case sneakers, sportsShoes, formalShoes, boots, sandals
    case sleepTop, sleepPants, sleepShorts
    case accessory

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .tshirt: "T-shirt"
        case .shirt: "Shirt"
        case .sweater: "Sweater"
        case .hoodie: "Hoodie"
        case .jacket: "Jacket"
        case .coat: "Coat"
        case .blazer: "Blazer"
        case .dress: "Dress"
        case .skirt: "Skirt"
        case .jeans: "Jeans"
        case .trousers: "Trousers"
        case .shorts: "Casual shorts"
        case .denimShorts: "Denim shorts"
        case .formalShorts: "Formal shorts"
        case .activewear: "Activewear"
        case .sneakers: "Sneakers"
        case .sportsShoes: "Sports shoes"
        case .formalShoes: "Formal shoes"
        case .boots: "Boots"
        case .sandals: "Sandals"
        case .sleepTop: "Sleep T-shirt"
        case .sleepPants: "Sleep pants"
        case .sleepShorts: "Sleep shorts"
        case .accessory: "Accessory"
        }
    }

    var symbolName: String {
        switch self {
        case .tshirt, .shirt, .sweater, .hoodie, .activewear: "tshirt"
        case .jacket, .blazer: "jacket"
        case .coat: "coat"
        case .dress, .skirt: "figure.stand.dress"
        case .jeans, .trousers, .shorts, .denimShorts, .formalShorts: "hanger"
        case .sneakers, .formalShoes, .sandals: "shoe"
        case .sportsShoes: "figure.run"
        case .boots: "shoe.2"
        case .sleepTop, .sleepPants, .sleepShorts: "moon.zzz.fill"
        case .accessory: "eyeglasses"
        }
    }

    var slot: OutfitSlot {
        switch self {
        case .tshirt, .shirt, .sweater, .hoodie, .activewear: .top
        case .jeans, .trousers, .shorts, .denimShorts, .formalShorts, .skirt: .bottom
        case .dress: .onePiece
        case .jacket, .coat, .blazer: .outerwear
        case .sneakers, .sportsShoes, .formalShoes, .boots, .sandals: .shoes
        case .sleepTop, .sleepPants, .sleepShorts: .sleepwear
        case .accessory: .accessory
        }
    }

    /// Any kind of daytime shorts — kept out of offices and formal events, and bad in the rain.
    var isShorts: Bool {
        [.shorts, .denimShorts, .formalShorts].contains(self)
    }

    /// Sensible starting value; the user can correct it on the review screen.
    var defaultFormality: Formality {
        switch self {
        case .tshirt, .hoodie, .shorts, .denimShorts, .activewear, .sneakers, .sportsShoes, .sandals,
             .sleepTop, .sleepPants, .sleepShorts: .casual
        case .sweater, .jeans, .skirt, .formalShorts, .jacket, .boots, .accessory: .smartCasual
        case .shirt, .trousers, .coat, .dress: .business
        case .blazer, .formalShoes: .formal
        }
    }

    /// 1 = very light (summer), 5 = very warm (winter).
    var defaultWarmth: Int {
        switch self {
        case .tshirt, .shorts, .denimShorts, .formalShorts, .sandals, .activewear, .sleepTop, .sleepShorts: 1
        case .shirt, .skirt, .dress, .sneakers, .sportsShoes, .accessory, .sleepPants: 2
        case .jeans, .trousers, .formalShoes, .blazer: 3
        case .sweater, .hoodie, .jacket, .boots: 4
        case .coat: 5
        }
    }
}

nonisolated enum Formality: Int, Codable, CaseIterable, Identifiable {
    case casual = 1, smartCasual, business, formal

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .casual: "Casual"
        case .smartCasual: "Smart casual"
        case .business: "Business"
        case .formal: "Formal"
        }
    }
}

nonisolated enum ClothingColor: String, Codable, CaseIterable, Identifiable {
    case black, white, gray, navy, blue, red, green, yellow, orange, pink, purple, brown, beige

    var id: String { rawValue }

    var displayName: String { rawValue.capitalized }

    /// Reference RGB used both for swatches and for nearest-colour matching.
    var rgb: (r: Double, g: Double, b: Double) {
        switch self {
        case .black: (0.08, 0.08, 0.08)
        case .white: (0.95, 0.95, 0.95)
        case .gray: (0.55, 0.55, 0.55)
        case .navy: (0.10, 0.15, 0.35)
        case .blue: (0.25, 0.45, 0.80)
        case .red: (0.80, 0.15, 0.15)
        case .green: (0.20, 0.55, 0.25)
        case .yellow: (0.95, 0.85, 0.25)
        case .orange: (0.95, 0.55, 0.15)
        case .pink: (0.95, 0.60, 0.75)
        case .purple: (0.50, 0.25, 0.60)
        case .brown: (0.45, 0.30, 0.18)
        case .beige: (0.85, 0.78, 0.62)
        }
    }

    var swatch: Color { Color(red: rgb.r, green: rgb.g, blue: rgb.b) }

    /// Neutrals pair with anything; used later by the outfit scorer.
    var isNeutral: Bool {
        [.black, .white, .gray, .navy, .beige, .brown].contains(self)
    }

    /// Names an RGB value (0...1) the way a person would.
    ///
    /// Works in hue / saturation / brightness rather than RGB distance: in RGB a shadowed
    /// red sits closer to "brown" and faded denim closer to "gray", which is how people
    /// *don't* describe clothes.
    static func nearest(r: Double, g: Double, b: Double) -> ClothingColor {
        let maxC = max(r, g, b), minC = min(r, g, b)
        let brightness = maxC
        let saturation = maxC == 0 ? 0 : (maxC - minC) / maxC

        var hue = 0.0   // degrees 0..<360
        if maxC != minC {
            let delta = maxC - minC
            if maxC == r { hue = 60 * ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
            else if maxC == g { hue = 60 * ((b - r) / delta + 2) }
            else { hue = 60 * ((r - g) / delta + 4) }
            if hue < 0 { hue += 360 }
        }

        // Achromatic colours first.
        if brightness < 0.2 { return .black }
        if saturation < 0.15 {
            if brightness > 0.85 { return .white }
            return brightness < 0.3 ? .black : .gray
        }

        // Warm, washed-out tones: cream / khaki / tan.
        if (20..<60).contains(hue) && saturation < 0.4 && brightness > 0.6 { return .beige }

        switch hue {
        case 345..<360, 0..<15:
            if brightness < 0.4 && saturation < 0.6 { return .brown }
            return saturation < 0.45 && brightness > 0.7 ? .pink : .red
        case 15..<45:
            return brightness < 0.65 ? .brown : .orange
        case 45..<70:
            return brightness < 0.5 ? .brown : .yellow
        case 70..<170:
            return .green
        case 170..<255:
            return brightness < 0.45 ? .navy : .blue
        case 255..<290:
            return .purple
        default: // 290..<345
            return .pink
        }
    }
}

nonisolated enum ClothingPattern: String, Codable, CaseIterable, Identifiable {
    case solid, striped, plaid, checked, floral, polkaDot, graphic, printed

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .solid: "Solid"
        case .striped: "Striped"
        case .plaid: "Plaid / flannel"
        case .checked: "Checked / gingham"
        case .floral: "Floral"
        case .polkaDot: "Polka dot"
        case .graphic: "Graphic / logo"
        case .printed: "Other print"
        }
    }
}

// MARK: - Persistent model

@Model
final class ClothingItem {
    var id: UUID
    var name: String
    var categoryRaw: String
    var colorRaw: String
    // Defaults let SwiftData migrate items saved before these fields existed.
    var secondaryColorRaw: String? = nil
    var patternRaw: String = ClothingPattern.solid.rawValue
    var formalityRaw: Int
    var warmth: Int
    var isFavorite: Bool
    var dateAdded: Date

    // Wear history, used to rotate less-worn items and avoid repeating yesterday.
    var timesWorn: Int
    var lastWornDate: Date?

    /// In the wash, so it can't be worn until it's marked back in the wardrobe.
    /// Outfit suggestions only use items that are in the wardrobe.
    var isInLaundry: Bool = false

    // What the tagger guessed vs. what the user confirmed. Rows where these
    // differ are exported later as training data for the CreateML classifier.
    var suggestedCategoryRaw: String?
    var suggestionConfidence: Double

    @Attribute(.externalStorage) var imageData: Data
    @Attribute(.externalStorage) var thumbnailData: Data

    init(
        name: String,
        category: ClothingCategory,
        color: ClothingColor,
        secondaryColor: ClothingColor?,
        pattern: ClothingPattern,
        formality: Formality,
        warmth: Int,
        imageData: Data,
        thumbnailData: Data,
        suggestedCategory: ClothingCategory?,
        suggestionConfidence: Double
    ) {
        self.id = UUID()
        self.name = name
        self.categoryRaw = category.rawValue
        self.colorRaw = color.rawValue
        self.secondaryColorRaw = secondaryColor?.rawValue
        self.patternRaw = pattern.rawValue
        self.formalityRaw = formality.rawValue
        self.warmth = warmth
        self.isFavorite = false
        self.dateAdded = .now
        self.timesWorn = 0
        self.lastWornDate = nil
        self.suggestedCategoryRaw = suggestedCategory?.rawValue
        self.suggestionConfidence = suggestionConfidence
        self.imageData = imageData
        self.thumbnailData = thumbnailData
    }

    var category: ClothingCategory {
        get { ClothingCategory(rawValue: categoryRaw) ?? .accessory }
        set { categoryRaw = newValue.rawValue }
    }

    var color: ClothingColor {
        get { ClothingColor(rawValue: colorRaw) ?? .gray }
        set { colorRaw = newValue.rawValue }
    }

    var secondaryColor: ClothingColor? {
        get { secondaryColorRaw.flatMap(ClothingColor.init(rawValue:)) }
        set { secondaryColorRaw = newValue?.rawValue }
    }

    var pattern: ClothingPattern {
        get { ClothingPattern(rawValue: patternRaw) ?? .solid }
        set { patternRaw = newValue.rawValue }
    }

    var formality: Formality {
        get { Formality(rawValue: formalityRaw) ?? .casual }
        set { formalityRaw = newValue.rawValue }
    }

    /// True when the user overrode the auto-tag — a useful training example.
    var wasCorrected: Bool {
        guard let suggestedCategoryRaw else { return false }
        return suggestedCategoryRaw != categoryRaw
    }
}
