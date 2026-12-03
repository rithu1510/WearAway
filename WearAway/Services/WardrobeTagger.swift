import CoreML
import Foundation
import Vision

/// Which tagger produced a suggestion — shown to the user so they know how much to trust it.
nonisolated enum TagSource: Sendable {
    case appleIntelligence
    case customModel
    case builtInClassifier
    /// No tagger could run (e.g. in the iOS Simulator); only colours were detected.
    case unavailable
}

/// The tagger's best guess for a photo. Shown to the user to confirm or correct.
nonisolated struct TagSuggestion: Sendable {
    var category: ClothingCategory?
    var confidence: Double
    var color: ClothingColor
    var secondaryColor: ClothingColor?
    var pattern: ClothingPattern = .solid
    /// Only Apple Intelligence fills these in; otherwise the category defaults are used.
    var formality: Formality?
    var warmth: Int?
    var name: String?
    var source: TagSource
    /// Top raw labels from the classifier, handy for debugging and training exports.
    var labels: [String]
}

/// Auto-tags clothing photos, trying the best available tagger first:
///
/// 1. Apple Intelligence (iOS 27+, supported devices) — reads type, colours, pattern, style.
/// 2. A CreateML `ClothingClassifier.mlmodel`, if one is added to the target
///    (its labels should match `ClothingCategory` raw values).
/// 3. Vision's built-in `ClassifyImageRequest` taxonomy, mapped onto our categories.
///
/// Colours always come from pixel analysis unless Apple Intelligence supplies them.
/// Vision models can't run in the iOS Simulator, so there only colours are detected.
nonisolated enum WardrobeTagger {

    @concurrent
    static func suggest(for imageData: Data) async -> TagSuggestion {
        if #available(iOS 27.0, *), let suggestion = await AppleIntelligenceTagger.suggest(for: imageData) {
            return suggestion
        }

        let colors = ImageProcessor.dominantColors(of: imageData)
        var suggestion = TagSuggestion(
            category: nil, confidence: 0,
            color: colors?.primary ?? .gray, secondaryColor: colors?.secondary,
            source: .unavailable, labels: []
        )

//        #if targetEnvironment(simulator)
//        return suggestion
//        #else
        if let custom = await customModelSuggestion(for: imageData) {
            suggestion.category = custom.category
            suggestion.confidence = custom.confidence
            suggestion.source = .customModel
            suggestion.labels = [custom.category.rawValue]
            return suggestion
        }

        do {
            let observations = try await ClassifyImageRequest().perform(on: imageData)
                .filter { $0.confidence > 0.1 }
                .sorted { $0.confidence > $1.confidence }

            // Score each category by the strongest label that maps to it.
            var scores: [ClothingCategory: Double] = [:]
            for observation in observations {
                guard let category = category(forLabel: observation.identifier) else { continue }
                scores[category] = max(scores[category] ?? 0, Double(observation.confidence))
            }
            // A watch or bag in a photo of someone wearing a shirt shouldn't win over the clothes.
            if scores.keys.contains(where: { $0 != .accessory }) {
                scores[.accessory] = nil
            }
            let best = scores.max { $0.value < $1.value }

            suggestion.category = best?.key
            suggestion.confidence = best?.value ?? 0
            suggestion.source = .builtInClassifier
            suggestion.labels = observations.prefix(5).map(\.identifier)
        } catch {
            // Leave source as .unavailable so the UI says auto-detect didn't run.
        }
        return suggestion
//        #endif
    }

    // MARK: - Built-in taxonomy mapping

    /// Ordered most-specific first so "sweatshirt" doesn't match "shirt", etc.
    private static let keywordRules: [(keywords: [String], category: ClothingCategory)] = [
        (["pajama", "pyjama", "nightwear", "sleepwear", "nightgown", "loungewear"], .sleepPants),
        (["jean_short", "denim_short", "cutoff"], .denimShorts),
        (["running_shoe", "athletic_shoe", "trainer", "cleat", "spike"], .sportsShoes),
        (["jean", "denim"], .jeans),
        (["sweatshirt", "hoodie"], .hoodie),
        (["t_shirt", "tshirt", "tee", "jersey"], .tshirt),
        (["blazer", "suit", "tuxedo"], .blazer),
        (["coat", "parka", "trench", "overcoat"], .coat),
        (["jacket", "windbreaker", "vest"], .jacket),
        (["sweater", "cardigan", "knit", "pullover"], .sweater),
        (["shirt", "blouse", "polo"], .shirt),
        (["legging", "sportswear", "athletic", "gym", "yoga"], .activewear),
        (["dress", "gown"], .dress),
        (["skirt"], .skirt),
        (["shorts"], .shorts),
        (["trouser", "pants", "slacks", "chino"], .trousers),
        (["sneaker"], .sneakers),
        (["boot"], .boots),
        (["sandal", "flip_flop", "slipper"], .sandals),
        (["loafer", "oxford", "heel", "pump", "dress_shoe", "shoe", "footwear"], .formalShoes),
        (["hat", "cap", "scarf", "tie", "belt", "bag", "handbag", "watch", "sunglasses", "glove", "jewelry"], .accessory)
    ]

    private static func category(forLabel label: String) -> ClothingCategory? {
        let label = label.lowercased()
        return keywordRules.first { rule in
            rule.keywords.contains { label.contains($0) }
        }?.category
    }

    // MARK: - Optional CreateML model (v2)

    private static func customModelSuggestion(for imageData: Data) async -> (category: ClothingCategory, confidence: Double)? {
        guard let url = Bundle.main.url(forResource: "ClothingClassifier", withExtension: "mlmodelc"),
              let model = try? MLModel(contentsOf: url),
              let container = try? CoreMLModelContainer(model: model, featureProvider: nil),
              let results = try? await CoreMLRequest(model: container).perform(on: imageData)
        else { return nil }

        let top = results
            .compactMap { $0 as? ClassificationObservation }
            .max { $0.confidence < $1.confidence }

        guard let top, let category = ClothingCategory(rawValue: top.identifier) else { return nil }
        return (category, Double(top.confidence))
    }
}
