import SwiftUI
import SwiftData

struct FOAddTransactionView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    /// Pass an existing record to enter edit mode; nil = new record
    var editingRecord: FOTransactionRecord? = nil

    @State private var amount: String = ""
    @State private var note: String = ""
    @State private var category: FOTransactionCategory = .food
    @State private var isIncome: Bool = false
    @State private var date: Date = Date()
    @State private var currency: FOCurrency = .cny

    private var isEditing: Bool { editingRecord != nil }

    var body: some View {
        NavigationStack {
            Form {
                // 收支切换
                Section {
                    Picker("", selection: $isIncome) {
                        Text("支出").tag(false)
                        Text("收入").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.foCard)
                }

                Section("金额") {
                    HStack {
                        Picker("货币", selection: $currency) {
                            ForEach(FOCurrency.allCases) { c in
                                Text(c.rawValue).tag(c)
                            }
                        }
                        .pickerStyle(.menu)
                        .foregroundStyle(Color.foAccent)
                        TextField("0.00", text: $amount)
                            .keyboardType(.decimalPad)
                            .font(.title2.bold())
                            .foregroundStyle(isIncome ? Color.foAccent : Color.foPrimary)
                    }
                    .listRowBackground(Color.foCard)
                }

                Section("分类") {
                    Picker("分类", selection: $category) {
                        ForEach(FOTransactionCategory.allCases) { cat in
                            Label(cat.displayName, systemImage: cat.icon).tag(cat)
                        }
                    }
                    .pickerStyle(.wheel)
                    .listRowBackground(Color.foCard)
                }

                Section("备注 & 日期") {
                    TextField("备注（可选）", text: $note)
                        .listRowBackground(Color.foCard)
                    DatePicker("日期", selection: $date, displayedComponents: .date)
                        .listRowBackground(Color.foCard)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.foBackground)
            .navigationTitle(isEditing ? "编辑记录" : "新增记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Color.foTextSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .bold()
                        .foregroundStyle(isIncome ? Color.foAccent : Color.foPrimary)
                        .disabled(amount.isEmpty)
                }
            }
            .onAppear { prefill() }
        }
    }

    private func prefill() {
        guard let r = editingRecord else { return }
        amount   = r.amount.foFormatted()
        note     = r.note ?? ""
        category = r.category
        isIncome = r.isIncome
        date     = r.date
        currency = FOCurrency(rawValue: r.currency) ?? .cny
    }

    private func save() {
        guard let value = Decimal(string: amount), value > 0 else { return }
        if let r = editingRecord {
            r.amount   = value
            r.currency = currency.rawValue
            r.category = category
            r.note     = note.isEmpty ? nil : note
            r.date     = date
            r.isIncome = isIncome
        } else {
            let record = FOTransactionRecord(
                amount: value,
                currency: currency.rawValue,
                category: category,
                note: note.isEmpty ? nil : note,
                date: date,
                isIncome: isIncome
            )
            modelContext.insert(record)
        }
        dismiss()
    }
}

