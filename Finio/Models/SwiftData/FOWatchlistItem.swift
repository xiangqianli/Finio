import Foundation
import SwiftData

enum FOMarket: String, Codable, CaseIterable, Identifiable {
    case aStock, hkStock, usStock, fund
    var id: String { rawValue }
}

@Model
final class FOWatchlistItem {
    @Attribute(.unique) var id: UUID
    var symbol: String
    var market: FOMarket
    var name: String
    var sortOrder: Int
    
    init(id: UUID = UUID(), symbol: String, market: FOMarket, name: String, sortOrder: Int) {
        self.id = id
        self.symbol = symbol
        self.market = market
        self.name = name
        self.sortOrder = sortOrder
    }
}
