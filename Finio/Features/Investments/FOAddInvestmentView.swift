import SwiftUI
import SwiftData

struct FOAddInvestmentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var assetName: String = ""
    @State private var assetType: FOAssetType = .aStock
    @State private var buyPrice: String = ""
    @State private var quantity: String = ""
    @State private var buyDate: Date = Date()
    @State private var note: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("资产信息") {
                    TextField("资产名称", text: $assetName)
                        .listRowBackground(Color.foCard)
                    Picker("类型", selection: $assetType) {
                        ForEach(FOAssetType.allCases) { t in
                            Label(t.displayName, systemImage: t.icon).tag(t)
                        }
                    }
                    .foregroundStyle(Color.foAccent)
                    .listRowBackground(Color.foCard)
                }
                Section("买入信息") {
                    HStack {
                        Text("买入价")
                            .foregroundStyle(Color.foTextSecondary)
                        Spacer()
                        TextField("0.00", text: $buyPrice)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.body.bold())
                            .foregroundStyle(Color.foAccent)
                    }
                    .listRowBackground(Color.foCard)
                    HStack {
                        Text("数量/份额")
                            .foregroundStyle(Color.foTextSecondary)
                        Spacer()
                        TextField("0.00", text: $quantity)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.body.bold())
                            .foregroundStyle(Color.foAccent)
                    }
                    .listRowBackground(Color.foCard)
                    DatePicker("买入日期", selection: $buyDate, displayedComponents: .date)
                        .listRowBackground(Color.foCard)
                }
                Section("备注") {
                    TextField("备注（可选）", text: $note)
                        .listRowBackground(Color.foCard)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.foBackground)
            .navigationTitle("新增持仓")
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
                        .disabled(assetName.isEmpty || buyPrice.isEmpty || quantity.isEmpty)
                }
            }
        }
    }

    private func save() {
        guard let price = Decimal(string: buyPrice), let qty = Decimal(string: quantity) else { return }
        let record = FOInvestmentRecord(
            assetName: assetName,
            assetType: assetType,
            buyPrice: price,
            quantity: qty,
            buyDate: buyDate,
            note: note.isEmpty ? nil : note
        )
        modelContext.insert(record)
        dismiss()
    }
}
