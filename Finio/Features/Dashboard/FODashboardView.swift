import SwiftUI
import SwiftData

// MARK: - Dashboard

struct FODashboardView: View {
    @Query private var allRecords: [FOTransactionRecord]
    @State private var currentMonth: Date = Date()
    @State private var selectedDay: Date? = nil

    private let cal = Calendar.current

    // MARK: - Computed helpers

    private var monthLabel: String {
        let f = DateFormatter(); f.dateFormat = "yyyy年M月"; return f.string(from: currentMonth)
    }
    private func shiftMonth(by value: Int) {
        withAnimation(.easeInOut(duration: 0.2)) {
            currentMonth = cal.date(byAdding: .month, value: value, to: currentMonth) ?? currentMonth
            selectedDay = nil
        }
    }

    private var monthRecords: [FOTransactionRecord] {
        allRecords.filter { cal.isDate($0.date, equalTo: currentMonth, toGranularity: .month) }
    }
    private var expenseTotal: Decimal { monthRecords.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount } }
    private var incomeTotal:  Decimal { monthRecords.filter {  $0.isIncome }.reduce(0) { $0 + $1.amount } }

    // Day-level aggregates
    private func expense(on day: Date) -> Decimal {
        allRecords.filter { !$0.isIncome && cal.isDate($0.date, inSameDayAs: day) }
                  .reduce(0) { $0 + $1.amount }
    }
    private func income(on day: Date) -> Decimal {
        allRecords.filter { $0.isIncome && cal.isDate($0.date, inSameDayAs: day) }
                  .reduce(0) { $0 + $1.amount }
    }
    private func records(on day: Date) -> [FOTransactionRecord] {
        allRecords.filter { cal.isDate($0.date, inSameDayAs: day) }
                  .sorted { $0.date > $1.date }
    }

    // Most recent 7 days, oldest → newest (today last)
    private var recentDays: [Date] {
        (0..<7).compactMap { cal.date(byAdding: .day, value: -6 + $0, to: cal.startOfDay(for: Date())) }
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {

                // ── Hero summary card ──
                FOSummaryHeroCard(expense: expenseTotal, income: incomeTotal, monthLabel: monthLabel,
                                  onPrev: { shiftMonth(by: -1) },
                                  onNext: { shiftMonth(by: 1) })
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 20)

                // ── 近7天 strip ──
                HStack(spacing: 0) {
                    ForEach(recentDays, id: \.self) { day in
                        FOCalendarDayCell(
                            day: day,
                            expense: expense(on: day),
                            income: income(on: day),
                            isToday: cal.isDateInToday(day),
                            isSelected: selectedDay.map { cal.isDate($0, inSameDayAs: day) } ?? false
                        )
                        .onTapGesture {
                            withAnimation(.spring(response: 0.25)) {
                                let tapped = selectedDay.map { cal.isDate($0, inSameDayAs: day) } ?? false
                                selectedDay = tapped ? nil : day
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(Color.foCard)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
                .padding(.horizontal, 16)

                // ── Selected day detail ──
                if let day = selectedDay {
                    let dayRecords = records(on: day)
                    if !dayRecords.isEmpty {
                        FODayDetailPanel(day: day, records: dayRecords)
                            .padding(.horizontal, 16)
                            .padding(.top, 12)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }

                // ── 行情快讯 ──
                FOMarketBannerView()
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
                    .padding(.bottom, 32)
            }
        }
        .background(Color.foBackground)
    }
}

// MARK: - Summary Hero Card

private struct FOSummaryHeroCard: View {
    let expense: Decimal
    let income: Decimal
    let monthLabel: String
    let onPrev: () -> Void
    let onNext: () -> Void

    var body: some View {
        ZStack {
            FOGradient.hero
                .clipShape(RoundedRectangle(cornerRadius: 24))

            VStack(spacing: 0) {
                // Month nav
                HStack {
                    Button(action: onPrev) {
                        Image(systemName: "chevron.left")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    Spacer()
                    Text(monthLabel)
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                    Spacer()
                    Button(action: onNext) {
                        Image(systemName: "chevron.right")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)

                Divider().background(.white.opacity(0.2)).padding(.horizontal, 20).padding(.vertical, 14)

                // Stats row
                HStack(spacing: 0) {
                    VStack(spacing: 4) {
                        Text("消费支出")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                        Text("¥\(expense.foFormatted(fractionDigits: 0))")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)

                    Rectangle()
                        .fill(.white.opacity(0.25))
                        .frame(width: 1, height: 36)

                    VStack(spacing: 4) {
                        Text("理财收入")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                        Text("¥\(income.foFormatted(fractionDigits: 0))")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.bottom, 20)
            }
        }
    }
}

// MARK: - Calendar Day Cell

private struct FOCalendarDayCell: View {
    let day: Date
    let expense: Decimal
    let income: Decimal
    let isToday: Bool
    let isSelected: Bool

    private static let weekdayFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "EEE"; f.locale = Locale(identifier: "zh_CN"); return f
    }()
    private static let dayFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "d"; return f
    }()

    private var weekLabel: String { Self.weekdayFmt.string(from: day) }
    private var dayNumber: String { Self.dayFmt.string(from: day) }
    private var hasExpense: Bool { expense > 0 }
    private var hasIncome: Bool  { income > 0 }

    var body: some View {
        VStack(spacing: 4) {
            // Weekday label
            Text(weekLabel)
                .font(.caption2)
                .foregroundStyle(isToday ? Color.foPrimary : Color.foTextSecondary)

            // Day number circle
            ZStack {
                if isSelected {
                    Circle()
                        .fill(FOGradient.primary)
                        .frame(width: 30, height: 30)
                } else if isToday {
                    Circle()
                        .strokeBorder(Color.foPrimary, lineWidth: 1.5)
                        .frame(width: 30, height: 30)
                }
                Text(dayNumber)
                    .font(.subheadline)
                    .foregroundStyle(isSelected ? .white : (isToday ? Color.foPrimary : Color.foTextPrimary))
            }
            .frame(width: 30, height: 30)

            // Dot indicators
            HStack(spacing: 3) {
                Circle()
                    .fill(hasExpense ? Color.foPrimary : Color.clear)
                    .frame(width: 4, height: 4)
                Circle()
                    .fill(hasIncome ? Color.foAccent : Color.clear)
                    .frame(width: 4, height: 4)
            }
            .frame(height: 5)
        }
        .frame(maxWidth: .infinity, minHeight: 60)
    }
}

// MARK: - Day Detail Panel

private struct FODayDetailPanel: View {
    let day: Date
    let records: [FOTransactionRecord]

    private var title: String {
        let f = DateFormatter(); f.dateFormat = "M月d日 EEEE"; f.locale = Locale(identifier: "zh_CN")
        return f.string(from: day)
    }
    private var dayExpense: Decimal { records.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount } }
    private var dayIncome:  Decimal { records.filter {  $0.isIncome }.reduce(0) { $0 + $1.amount } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.foTextPrimary)
                Spacer()
                if dayExpense > 0 {
                    Text("-¥\(dayExpense.foFormatted(fractionDigits: 0))")
                        .font(.caption.bold())
                        .foregroundStyle(Color.foPrimary)
                }
                if dayIncome > 0 {
                    Text("+¥\(dayIncome.foFormatted(fractionDigits: 0))")
                        .font(.caption.bold())
                        .foregroundStyle(Color.foAccentDark)
                }
            }

            // Record rows
            VStack(spacing: 0) {
                ForEach(records) { record in
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(record.isIncome ? FOGradient.accent : FOGradient.primary)
                                .frame(width: 34, height: 34)
                            Image(systemName: record.category.icon)
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.category.displayName)
                                .font(.subheadline)
                                .foregroundStyle(Color.foTextPrimary)
                            if let note = record.note, !note.isEmpty {
                                Text(note)
                                    .font(.caption2)
                                    .foregroundStyle(Color.foTextSecondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        Text("\(record.isIncome ? "+" : "-")¥\(record.amount.foFormatted())")
                            .font(.subheadline.bold())
                            .foregroundStyle(record.isIncome ? Color.foAccentDark : Color.foPrimary)
                    }
                    .padding(.vertical, 10)

                    if record.id != records.last?.id {
                        Divider().padding(.leading, 46)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.foCard)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
    }
}

// MARK: - Market Banner

private struct FOMarketBannerView: View {
    private let indices = [("上证", true), ("深证", false), ("标普", true), ("黄金", true)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("行情快讯")
                .font(.caption)
                .foregroundStyle(Color.foTextSecondary)
                .padding(.horizontal, 2)
            HStack(spacing: 8) {
                ForEach(indices, id: \.0) { name, up in
                    VStack(spacing: 3) {
                        Text(name).font(.caption2).foregroundStyle(Color.foTextSecondary)
                        Text("--").font(.caption.bold()).foregroundStyle(Color.foTextPrimary)
                        Text("--").font(.caption2).foregroundStyle(up ? Color.foPrimary : Color.foAccent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.foCard)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .shadow(color: .black.opacity(0.04), radius: 4, y: 1)
                }
            }
        }
    }
}

#Preview {
    FODashboardView()
        .modelContainer(for: [FOTransactionRecord.self], inMemory: true)
}
