import Foundation
import SwiftData

enum FOAssetType: String, Codable, CaseIterable, Identifiable {
    case gold, aStock, usStock, fund, bond
    var id: String { rawValue }
}

@Model
final class FOInvestmentRecord {
    @Attribute(.unique) var id: UUID
    var assetName: String
    var assetType: FOAssetType
    var buyPrice: Decimal
    var quantity: Decimal
    var buyDate: Date
    var note: String?
    
    init(id: UUID = UUID(), assetName: String, assetType: FOAssetType, buyPrice: Decimal, quantity: Decimal, buyDate: Date, note: String? = nil) {
        self.id = id
        self.assetName = assetName
        self.assetType = assetType
        self.buyPrice = buyPrice
        self.quantity = quantity
        self.buyDate = buyDate
        self.note = note
    }
}
