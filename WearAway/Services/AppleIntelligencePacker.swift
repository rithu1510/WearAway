import Foundation
import FoundationModels

/// One wardrobe item as the on-device model sees it. Uses a short ID ("i3") instead of a
/// UUID so the model can refer to items reliably.
nonisolated struct PackingCandidate: Sendable {
    let shortID: String
    let name: String
    let category: String
    let color: String
    let pattern: String
    let formality: Int
    let warmth: Int
    let size: Double

    var promptLine: String {
        "\(shortID) | \(name) | \(category) | \(color), \(pattern) | style \(formality)/4 | warmth \(warmth)/5 | size \(size.formatted(.number.precision(.fractionLength(0...1))))"
    }
}

/// The model's packing choices, by short ID.
@available(iOS 27.0, *)
@Generable
nonisolated struct GeneratedPackingPlan {
    @Guide(description: "IDs of what to wear while travelling: one comfortable top, one bottom (or one dress instead of both), one pair of shoes, and optionally one layer.")
    var travelOutfit: [String]

    @Guide(description: "IDs of every item to pack in the bag. Do not include the travel outfit items.")
    var packed: [String]

    @Guide(description: "Short, practical packing tips specific to this trip, one sentence each.", .count(2...4))
    var tips: [String]
}

/// Asks the on-device Apple Intelligence model to choose clothes for a trip. Returns nil
/// whenever it can't help, so `TripPlanner` falls back to its own rules.
nonisolated enum AppleIntelligencePacker {

    @available(iOS 27.0, *)
    static func suggest(for tripSummary: String, candidates: [PackingCandidate]) async -> GeneratedPackingPlan? {
        let model = SystemLanguageModel.default
        guard model.isAvailable, !candidates.isEmpty else { return nil }

        let session = LanguageModelSession(model: model, instructions: """
            You are a stylist packing a suitcase from the traveller's own wardrobe. Pick pieces \
            that mix and match: mostly neutral bottoms, tops that go with several bottoms, and at \
            most one bold pattern. Match the season and planned activities. For the travel day pick \
            comfortable, relaxed clothes — light and breathable for a road trip; on a flight, closed \
            shoes and a warm layer because cabins get cold. Stay within the bag space. Only use IDs \
            from the list.
            """)

        let prompt = """
            \(tripSummary)

            Wardrobe (ID | name | type | colour, pattern | style 1 casual–4 formal | warmth | size):
            \(candidates.map(\.promptLine).joined(separator: "\n"))
            """

        do {
            return try await session.respond(to: prompt, generating: GeneratedPackingPlan.self).content
        } catch {
            return nil
        }
    }
}
