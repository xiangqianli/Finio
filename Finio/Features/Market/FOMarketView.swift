import SwiftUI
import SwiftData

struct FOMarketView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var snapshots: [FOMarketSnapshot]
    @Query private var watchlist: [FOWatchlistItem]
    @State private var isRefreshing = false
    @State private var refreshError: String?
    @State private var isPresentingAddSheet = false
    @State private var shouldRefreshAfterAdd = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Index Cards
                    VStack(alignment: .leading, spacing: 10) {
                        Text("大盘指数")
                            .font(.headline)
                            .foregroundStyle(Color.foTextPrimary)
                            .padding(.horizontal, 16)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(FOMarketIndex.all) { index in
                                    FOIndexCard(index: index, snapshot: snapshot(for: index.symbol))
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }

                    // Watchlist
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("自选")
                                .font(.headline)
                                .foregroundStyle(Color.foTextPrimary)
                            Spacer()
                            Button("+ 添加") {
                                isPresentingAddSheet = true
                            }
                                .font(.caption)
                                .foregroundStyle(Color.foAccent)
                        }
                        .padding(.horizontal, 16)

                        if watchlist.isEmpty {
                            FOEmptyStateView(icon: "star", title: "暂无自选", subtitle: "点击添加关注的股票或基金")
                                .padding(.horizontal, 16)
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(watchlist.sorted(by: { $0.sortOrder < $1.sortOrder })) { item in
                                    FOWatchlistRow(item: item, snapshot: snapshot(for: item.symbol))
                                    Divider().padding(.leading, 60)
                                }
                            }
                            .background(Color.foCard)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
                            .padding(.horizontal, 16)
                        }
                    }
                }
                .padding(.vertical, 16)
            }
            .background(Color.foBackground)
            .navigationTitle("行情")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $isPresentingAddSheet, onDismiss: {
                guard shouldRefreshAfterAdd else { return }
                shouldRefreshAfterAdd = false
                Task { await refreshMarket() }
            }) {
                FOAddWatchlistItemView {
                    shouldRefreshAfterAdd = true
                }
            }
            .task {
                guard snapshots.isEmpty else { return }
                await refreshMarket()
            }
            .alert("刷新失败", isPresented: Binding(
                get: { refreshError != nil },
                set: { if !$0 { refreshError = nil } }
            )) {
                Button("好的", role: .cancel) {
                    refreshError = nil
                }
            } message: {
                Text(refreshError ?? "请稍后再试")
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await refreshMarket() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .rotationEffect(.degrees(isRefreshing ? 360 : 0))
                            .animation(isRefreshing ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: isRefreshing)
                            .foregroundStyle(Color.foAccent)
                    }
                }
            }
        }
    }

    private func snapshot(for symbol: String) -> FOMarketSnapshot? {
        snapshots.first { $0.symbol == symbol }
    }

    @MainActor
    private func refreshMarket() async {
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            try await FOMarketDataService.shared.refresh(modelContext: modelContext, watchlist: watchlist)
        } catch {
            refreshError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

private struct FOIndexCard: View {
    let index: FOMarketIndex
    let snapshot: FOMarketSnapshot?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(index.name)
                .font(.caption)
                .foregroundStyle(Color.foTextSecondary)
            Text(snapshot.map { $0.price.foFormatted() } ?? "---")
                .font(.title3.bold())
                .foregroundStyle(Color.foTextPrimary)
            HStack(spacing: 3) {
                let change = snapshot?.changePercent ?? 0
                Image(systemName: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                Text(snapshot.map { String(format: "%.2f%%", $0.changePercent) } ?? "--")
                    .font(.caption.bold())
            }
            .foregroundStyle((snapshot?.changePercent ?? 0) >= 0 ? Color.foPrimary : Color.foAccent)
        }
        .padding(14)
        .frame(width: 120)
        .background(Color.foCard)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
    }
}

private struct FOWatchlistRow: View {
    let item: FOWatchlistItem
    let snapshot: FOMarketSnapshot?

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(FOGradient.accent)
                    .frame(width: 40, height: 40)
                Text(String(item.name.prefix(2)))
                    .font(.caption.bold())
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.foTextPrimary)
                Text(item.symbol)
                    .font(.caption)
                    .foregroundStyle(Color.foTextSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(snapshot.map { $0.price.foFormatted() } ?? "---")
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.foTextPrimary)
                let change = snapshot?.changePercent ?? 0
                Text(snapshot.map { String(format: "%+.2f%%", $0.changePercent) } ?? "--")
                    .font(.caption.bold())
                    .foregroundStyle(change >= 0 ? Color.foPrimary : Color.foAccent)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
    }
}
