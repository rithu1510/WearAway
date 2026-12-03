import Foundation
import SwiftData

/// A suggested outfit the user tapped "Not for me" on. The recommender avoids the exact
/// combination and, more gently, the same colour pairing.
@Model
final class DislikedOutfit {
    var itemIDs: [UUID]
    var colorRaws: [String]
    var date: Date

    init(_ outfit: OutfitSuggestion) {
        let dislike = OutfitDislike(outfit)
        self.itemIDs = Array(dislike.itemIDs)
        self.colorRaws = dislike.colors.map(\.rawValue).sorted()
        self.date = .now
    }

    var dislike: OutfitDislike {
        OutfitDislike(itemIDs: Set(itemIDs), colors: Set(colorRaws.compactMap(ClothingColor.init(rawValue:))))
    }
}
