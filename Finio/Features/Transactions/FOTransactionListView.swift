import SwiftUI
import SwiftData

struct FOTransactionListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \FOTransactionRecord.date, order: .reverse) private var records: [FOTransactionRecord]
    @State private var showAdd = false
    @State private var showSmartImport = false
    @State private var editingRecord: FOTransactionRecord? = nil

    var body: some View {
        NavigationStack {
            Group {
                if records.isEmpty {
                    FOEmptyStateView(
                        icon: "creditcard",
                        title: "还没有交易记录",
                        subtitle: "点击右下角 + 手动记录，或用截图智能导入"
                    )
                } else {
                    List {
                        ForEach(records) { record in
                            FOTransactionRow(record: record)
                                .listRowBackground(Color.foCard)
                                .listRowSeparatorTint(Color.foBorder)
                                .contentShape(Rectangle())
                                .onTapGesture { editingRecord = record }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        modelContext.delete(record)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                }
                                .swipeActions(edge: .leading) {
                                    Button {
                                        editingRecord = record
                                    } label: {
                                        Label("编辑", systemImage: "pencil")
                                    }
                                    .tint(Color.foAccentDark)
                                }
                        }
                    }
                    .listStyle(.plain)
                    .background(Color.foBackground)
                }
            }
            .navigationTitle("消费记录")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showAdd) {
                FOAddTransactionView()
            }
            .sheet(item: $editingRecord) { record in
                FOAddTransactionView(editingRecord: record)
            }
            .sheet(isPresented: $showSmartImport) {
                FOSmartImportView()
            }
            .overlay(alignment: .bottomTrailing) {
                VStack(spacing: 12) {
                    Button { showSmartImport = true } label: {
                        ZStack {
                            Circle()
                                .fill(FOGradient.accent)
                                .frame(width: 44, height: 44)
                                .shadow(color: Color.foAccentDark.opacity(0.3), radius: 8, y: 4)
                            Image(systemName: "doc.viewfinder")
                                .font(.body.bold())
                                .foregroundStyle(.white)
                        }
                    }
                    Button { showAdd = true } label: {
                        ZStack {
                            Circle()
                                .fill(FOGradient.primary)
                                .frame(width: 56, height: 56)
                                .shadow(color: Color.foPrimary.opacity(0.4), radius: 10, y: 5)
                            Image(systemName: "plus")
                                .font(.title2.bold())
                                .foregroundStyle(.white)
                        }
                    }
                }
                .padding(.trailing, 20)
                .padding(.bottom, 32)
            }
        }
    }
}

struct FOTransactionRow: View {
    let record: FOTransactionRecord
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(record.isIncome ? FOGradient.accent : FOGradient.primary)
                    .frame(width: 44, height: 44)
                Image(systemName: record.isIncome ? "arrow.down.left" : "arrow.up.right")
                    .foregroundStyle(.white)
                    .font(.subheadline.bold())
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(record.category.displayName)
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.foTextPrimary)
                if let note = record.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(Color.foTextSecondary)
                        .lineLimit(1)
                }
                Text(record.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2)
                    .foregroundStyle(Color.foTextSecondary)
            }
            Spacer()
            Text("\(record.isIncome ? "+" : "-")\(record.currency == "CNY" ? "¥" : "$")\(record.amount.foFormatted())")
                .font(.subheadline.bold())
                .foregroundStyle(record.isIncome ? Color.foAccent : Color.foPrimary)
        }
        .padding(.vertical, 4)
    }
}

extension FOTransactionCategory {
    var displayName: String {
        switch self {
        case .food: return "餐饮"
        case .transport: return "交通"
        case .shopping: return "购物"
        case .entertainment: return "娱乐"
        case .medical: return "医疗"
        case .housing: return "住房"
        case .education: return "教育"
        case .other: return "其他"
        }
    }
    var icon: String {
        switch self {
        case .food: return "fork.knife"
        case .transport: return "car.fill"
        case .shopping: return "bag.fill"
        case .entertainment: return "gamecontroller.fill"
        case .medical: return "cross.fill"
        case .housing: return "house.fill"
        case .education: return "book.fill"
        case .other: return "ellipsis.circle.fill"
        }
    }
}
