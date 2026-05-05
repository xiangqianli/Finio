import SwiftUI
import SwiftData

struct FOInvestmentListView: View {
    @Query(sort: \FOInvestmentRecord.buyDate, order: .reverse) private var records: [FOInvestmentRecord]
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            Group {
                if records.isEmpty {
                    FOEmptyStateView(
                        icon: "chart.line.uptrend.xyaxis",
                        title: "还没有投资记录",
                        subtitle: "点击右下角 + 开始记录持仓"
                    )
                } else {
                    List(records) { record in
                        FOInvestmentRow(record: record)
                            .listRowBackground(Color.foCard)
                            .listRowSeparatorTint(Color.foBorder)
                    }
                    .listStyle(.plain)
                    .background(Color.foBackground)
                }
            }
            .navigationTitle("投资记录")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showAdd) {
                FOAddInvestmentView()
            }
            .overlay(alignment: .bottomTrailing) {
                Button { showAdd = true } label: {
                    ZStack {
                        Circle()
                            .fill(FOGradient.accent)
                            .frame(width: 56, height: 56)
                            .shadow(color: Color.foAccentDark.opacity(0.4), radius: 10, y: 5)
                        Image(systemName: "plus")
                            .font(.title2.bold())
                            .foregroundStyle(.white)
                    }
                }
                .padding(.trailing, 20)
                .padding(.bottom, 32)
            }
        }
    }
}

struct FOInvestmentRow: View {
    let record: FOInvestmentRecord
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(FOGradient.accent)
                    .frame(width: 44, height: 44)
                Image(systemName: record.assetType.icon)
                    .foregroundStyle(.white)
                    .font(.subheadline.bold())
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(record.assetName)
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.foTextPrimary)
                Text(record.assetType.displayName)
                    .font(.caption)
                    .foregroundStyle(Color.foTextSecondary)
                Text("买入 \(record.buyDate.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption2)
                    .foregroundStyle(Color.foTextSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text("¥\(record.buyPrice.foFormatted())")
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.foTextPrimary)
                Text("× \(record.quantity.foFormatted())")
                    .font(.caption)
                    .foregroundStyle(Color.foTextSecondary)
            }
        }
        .padding(.vertical, 4)
    }
}

extension FOAssetType {
    var displayName: String {
        switch self {
        case .gold: return "黄金"
        case .aStock: return "A股"
        case .usStock: return "美股"
        case .fund: return "基金"
        case .bond: return "债券"
        }
    }
    var icon: String {
        switch self {
        case .gold: return "circle.hexagongrid.fill"
        case .aStock: return "chart.bar.fill"
        case .usStock: return "globe.americas.fill"
        case .fund: return "chart.pie.fill"
        case .bond: return "doc.text.fill"
        }
    }
}
