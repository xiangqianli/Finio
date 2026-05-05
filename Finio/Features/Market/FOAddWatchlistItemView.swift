import SwiftUI
import SwiftData

struct FOAddWatchlistItemView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var existingItems: [FOWatchlistItem]

    let onSaved: () -> Void

    @State private var market: FOMarket = .usStock
    @State private var symbol: String = ""
    @State private var name: String = ""
    @State private var validationMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("市场") {
                    Picker("市场", selection: $market) {
                        Text("美股").tag(FOMarket.usStock)
                        Text("港股").tag(FOMarket.hkStock)
                        Text("A股").tag(FOMarket.aStock)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.foCard)
                }

                Section("标的信息") {
                    TextField(symbolPlaceholder, text: $symbol)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .listRowBackground(Color.foCard)

                    TextField("名称，例如：Apple / 腾讯控股 / 贵州茅台", text: $name)
                        .autocorrectionDisabled()
                        .listRowBackground(Color.foCard)
                }

                if let validationMessage {
                    Section {
                        Text(validationMessage)
                            .font(.caption)
                            .foregroundStyle(Color.foPrimary)
                            .listRowBackground(Color.foCard)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.foBackground)
            .navigationTitle("新增自选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Color.foTextSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .bold()
                        .foregroundStyle(Color.foAccent)
                        .disabled(symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private var symbolPlaceholder: String {
        switch market {
        case .usStock:
            return "代码，例如 AAPL 或 TSLA"
        case .hkStock:
            return "代码，例如 0700 或 0005"
        case .aStock:
            return "代码，例如 600519 或 000001"
        case .fund:
            return "基金代码"
        }
    }

    private func save() {
        do {
            let normalizedSymbol = try normalizeSymbol(symbol)
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)

            guard !existingItems.contains(where: { $0.symbol.caseInsensitiveCompare(normalizedSymbol) == .orderedSame }) else {
                validationMessage = "这个标的已经在自选里了。"
                return
            }

            let nextSortOrder = (existingItems.map(\.sortOrder).max() ?? -1) + 1
            let item = FOWatchlistItem(symbol: normalizedSymbol, market: market, name: trimmedName, sortOrder: nextSortOrder)
            modelContext.insert(item)
            try modelContext.save()

            onSaved()
            dismiss()
        } catch {
            validationMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func normalizeSymbol(_ rawValue: String) throws -> String {
        let raw = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !raw.isEmpty else { throw ValidationError.emptySymbol }

        switch market {
        case .usStock:
            let cleaned = raw.replacingOccurrences(of: ".US", with: "")
            guard cleaned.range(of: "^[A-Z][A-Z0-9.-]{0,9}$", options: .regularExpression) != nil else {
                throw ValidationError.invalidSymbol
            }
            return cleaned
        case .hkStock:
            let cleaned = raw.replacingOccurrences(of: ".HK", with: "")
            guard cleaned.range(of: "^\\d{1,4}$", options: .regularExpression) != nil else {
                throw ValidationError.invalidSymbol
            }
            return cleaned.padding(toLength: 4, withPad: "0", startingAt: 0) + ".HK"
        case .aStock:
            let cleaned = raw.replacingOccurrences(of: ".SH", with: "").replacingOccurrences(of: ".SS", with: "").replacingOccurrences(of: ".SZ", with: "")
            guard cleaned.range(of: "^\\d{6}$", options: .regularExpression) != nil else {
                throw ValidationError.invalidSymbol
            }
            if cleaned.hasPrefix("6") || cleaned.hasPrefix("9") {
                return cleaned + ".SS"
            }
            if cleaned.hasPrefix("0") || cleaned.hasPrefix("3") {
                return cleaned + ".SZ"
            }
            throw ValidationError.invalidASymbol
        case .fund:
            throw ValidationError.unsupportedMarket
        }
    }
}

private extension FOAddWatchlistItemView {
    enum ValidationError: LocalizedError {
        case emptySymbol
        case invalidSymbol
        case invalidASymbol
        case unsupportedMarket

        var errorDescription: String? {
            switch self {
            case .emptySymbol:
                return "请输入标的代码。"
            case .invalidSymbol:
                return "代码格式不正确，请检查后再试。"
            case .invalidASymbol:
                return "A股代码需要是 6 位，并以 0、3、6、9 开头。"
            case .unsupportedMarket:
                return "暂不支持把基金加入这个自选入口。"
            }
        }
    }
}