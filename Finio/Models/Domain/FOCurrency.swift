import Foundation

enum FOCurrency: String, Codable, CaseIterable, Identifiable {
    case cny = "CNY"
    case usd = "USD"
    var id: String { rawValue }
}
