import Foundation
import SwiftData

@Model
final class FOMarketSnapshot {
    @Attribute(.unique) var id: UUID
    var symbol: String
    var date: Date
    var price: Decimal
    var changePercent: Double
    var cachedAt: Date
    
    init(id: UUID = UUID(), symbol: String, date: Date, price: Decimal, changePercent: Double, cachedAt: Date) {
        self.id = id
        self.symbol = symbol
        self.date = date
        self.price = price
        self.changePercent = changePercent
        self.cachedAt = cachedAt
    }
}
