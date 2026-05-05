import Foundation

struct FOMarketIndex: Identifiable, Equatable {
    let id: String
    let symbol: String
    let requestSymbol: String
    let name: String
    let market: FOMarket
    
    static let shanghai = FOMarketIndex(id: "shanghai", symbol: "000001.SS", requestSymbol: "000001.SS", name: "上证指数", market: .aStock)
    static let shenzhen = FOMarketIndex(id: "shenzhen", symbol: "399001.SZ", requestSymbol: "399001.SZ", name: "深证成指", market: .aStock)
    static let dowJones = FOMarketIndex(id: "dowjones", symbol: "^DJI", requestSymbol: "DIA", name: "道琼斯", market: .usStock)
    static let sp500 = FOMarketIndex(id: "sp500", symbol: "^GSPC", requestSymbol: "SPY", name: "标普500", market: .usStock)
    static let gold = FOMarketIndex(id: "gold", symbol: "GC=F", requestSymbol: "GLD", name: "黄金", market: .usStock)
    
    static let all: [FOMarketIndex] = [.shanghai, .shenzhen, .dowJones, .sp500, .gold]
}
