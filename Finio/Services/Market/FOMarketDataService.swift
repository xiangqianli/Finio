import Foundation
import SwiftData

struct FOMarketWatchlistRequest: Encodable {
    let includeIndices: Bool
    let items: [Item]

    struct Item: Encodable {
        let symbol: String
        let market: String
        let snapshotSymbol: String

        enum CodingKeys: String, CodingKey {
            case symbol
            case market
            case snapshotSymbol = "snapshot_symbol"
        }
    }

    enum CodingKeys: String, CodingKey {
        case includeIndices = "include_indices"
        case items
    }
}

struct FOMarketWatchlistResponse: Decodable {
    let data: Payload

    struct Payload: Decodable {
        let indices: [Snapshot]
        let watchlist: [Snapshot]
        let failedSymbols: [String]

        enum CodingKeys: String, CodingKey {
            case indices
            case watchlist
            case failedSymbols = "failed_symbols"
        }
    }

    struct Snapshot: Decodable {
        let snapshotSymbol: String
        let requestedSymbol: String
        let market: String
        let providerSymbol: String
        let name: String?
        let tradeDate: Date
        let close: Double
        let changePercent: Double

        enum CodingKeys: String, CodingKey {
            case snapshotSymbol = "snapshot_symbol"
            case requestedSymbol = "requested_symbol"
            case market
            case providerSymbol = "provider_symbol"
            case name
            case tradeDate = "trade_date"
            case close
            case changePercent = "change_percent"
        }
    }
}

enum FOMarketDataServiceError: LocalizedError {
    case invalidResponse
    case backendError(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "行情服务返回了无法识别的数据。"
        case .backendError(let message):
            return message
        }
    }
}

actor FOMarketDataService {
    static let shared = FOMarketDataService()

    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    private init(session: URLSession = .shared) {
        self.session = session

        let decoder = JSONDecoder()
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        decoder.dateDecodingStrategy = .formatted(formatter)
        self.decoder = decoder

        self.encoder = JSONEncoder()
    }

    func fetchMarketPayload(watchlist: [FOWatchlistItem]) async throws -> FOMarketWatchlistResponse.Payload {
        var request = URLRequest(url: baseURL().appendingPathComponent("api/v1/market/watchlist"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body = FOMarketWatchlistRequest(
            includeIndices: true,
            items: watchlist.compactMap(makeWatchlistItem)
        )
        request.httpBody = try encoder.encode(body)

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw FOMarketDataServiceError.invalidResponse
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "行情服务请求失败。"
            throw FOMarketDataServiceError.backendError(message)
        }

        let decoded = try decoder.decode(FOMarketWatchlistResponse.self, from: data)
        return decoded.data
    }

    @MainActor
    func refresh(modelContext: ModelContext, watchlist: [FOWatchlistItem]) async throws {
        let payload = try await fetchMarketPayload(watchlist: watchlist)
        try upsertSnapshots(payload.indices + payload.watchlist, in: modelContext)
    }

    private func makeWatchlistItem(from item: FOWatchlistItem) -> FOMarketWatchlistRequest.Item? {
        guard let market = backendMarket(for: item.market) else { return nil }
        return FOMarketWatchlistRequest.Item(symbol: item.symbol, market: market, snapshotSymbol: item.symbol)
    }

    private func backendMarket(for market: FOMarket) -> String? {
        switch market {
        case .aStock:
            return "CN"
        case .hkStock:
            return "HK"
        case .usStock:
            return "US"
        case .fund:
            return nil
        }
    }

    @MainActor
    private func upsertSnapshots(_ snapshots: [FOMarketWatchlistResponse.Snapshot], in modelContext: ModelContext) throws {
        let existingSnapshots = try modelContext.fetch(FetchDescriptor<FOMarketSnapshot>())
        var snapshotsBySymbol = Dictionary(uniqueKeysWithValues: existingSnapshots.map { ($0.symbol, $0) })

        for snapshot in snapshots {
            let tradeDate = snapshot.tradeDate
            let price = Decimal(snapshot.close)

            if let existing = snapshotsBySymbol[snapshot.snapshotSymbol] {
                existing.date = tradeDate
                existing.price = price
                existing.changePercent = snapshot.changePercent
                existing.cachedAt = Date()
            } else {
                let newSnapshot = FOMarketSnapshot(
                    symbol: snapshot.snapshotSymbol,
                    date: tradeDate,
                    price: price,
                    changePercent: snapshot.changePercent,
                    cachedAt: Date()
                )
                modelContext.insert(newSnapshot)
                snapshotsBySymbol[snapshot.snapshotSymbol] = newSnapshot
            }
        }

        try modelContext.save()
    }

    private func baseURL() -> URL {
        if let configured = ProcessInfo.processInfo.environment["FINIO_API_BASE_URL"],
           let url = URL(string: configured) {
            return url
        }

        return URL(string: "http://127.0.0.1:8000/")!
    }
}