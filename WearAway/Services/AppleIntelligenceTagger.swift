import CoreGraphics
import Foundation
import FoundationModels

/// Structured description the on-device model fills in for one clothing photo.
/// String fields are constrained to our own raw values so they map straight back to the enums.
@available(iOS 27.0, *)
@Generable
nonisolated struct GarmentDescription {
    @Guide(description: "False if the photo does not clearly show a garment, shoes or an accessory.")
    var isClothing: Bool

    @Guide(description: "Type of the main garment. tshirt = any short-sleeve tee or polo without a full button placket; shirt = button-up or collared shirt incl. flannel; formalShoes = loafers, oxfords, heels; sneakers = everyday casual sneakers; sportsShoes = running or training shoes; shorts = casual cotton/jersey shorts; denimShorts = jean shorts; formalShorts = tailored or chino shorts; sleepTop, sleepPants, sleepShorts = pyjamas or loungewear.",
           .anyOf(ClothingCategory.allCases.map(\.rawValue)))
    var category: String

    @Guide(description: "The colour covering most of the garment.", .anyOf(ClothingColor.allCases.map(\.rawValue)))
    var primaryColor: String

    @Guide(description: "Second most visible garment colour, or \"none\" for single-colour items.",
           .anyOf(["none"] + ClothingColor.allCases.map(\.rawValue)))
    var secondaryColor: String

    @Guide(description: "Fabric pattern. plaid = tartan / flannel checks; checked = small gingham squares.",
           .anyOf(ClothingPattern.allCases.map(\.rawValue)))
    var pattern: String

    @Guide(description: "How dressy the item is: 1 casual, 2 smart casual, 3 business, 4 formal.", .range(1...4))
    var formality: Int

    @Guide(description: "How warm it is to wear: 1 very light summer wear, 5 heavy winter wear.", .range(1...5))
    var warmth: Int

    @Guide(description: "A short everyday name of 2 to 4 words, e.g. \"Red flannel shirt\".")
    var name: String
}

/// Tags clothing photos with the on-device Apple Intelligence model (needs iOS 27 and an
/// Apple Intelligence–capable device with it turned on). Returns nil whenever it can't help,
/// so the caller falls back to the other taggers.
nonisolated enum AppleIntelligenceTagger {

    @available(iOS 27.0, *)
    static func suggest(for imageData: Data) async -> TagSuggestion? {
        let model = SystemLanguageModel.default
        guard model.isAvailable,
              model.capabilities.contains(.vision),
              let image = ImageProcessor.cgImage(from: imageData)
        else { return nil }

        let session = LanguageModelSession(model: model, instructions: """
            You label clothing photos for a wardrobe app. Describe only the single most \
            prominent garment. If a person is wearing several items, describe the top they wear.
            """)

        do {
            let description = try await session.respond(generating: GarmentDescription.self) {
                "Describe the clothing item in this photo."
                Attachment(image)
            }.content

            guard description.isClothing,
                  let category = ClothingCategory(rawValue: description.category)
            else { return nil }

            return TagSuggestion(
                category: category,
                confidence: 1,
                color: ClothingColor(rawValue: description.primaryColor) ?? .gray,
                secondaryColor: ClothingColor(rawValue: description.secondaryColor),
                pattern: ClothingPattern(rawValue: description.pattern) ?? .solid,
                formality: Formality(rawValue: description.formality),
                warmth: min(max(description.warmth, 1), 5),
                name: description.name,
                source: .appleIntelligence,
                labels: [description.category, description.pattern]
            )
        } catch {
            return nil
        }
    }
}
