import Foundation
import SwiftData

enum FOTransactionCategory: String, Codable, CaseIterable, Identifiable {
    case food, transport, shopping, entertainment, medical, housing, education, other
    var id: String { rawValue }
}

@Model
final class FOTransactionRecord {
    @Attribute(.unique) var id: UUID
    var amount: Decimal
    var currency: String
    var category: FOTransactionCategory
    var note: String?
    var date: Date
    var isIncome: Bool
    
    init(id: UUID = UUID(), amount: Decimal, currency: String, category: FOTransactionCategory, note: String? = nil, date: Date, isIncome: Bool) {
        self.id = id
        self.amount = amount
        self.currency = currency
        self.category = category
        self.note = note
        self.date = date
        self.isIncome = isIncome
    }
}
