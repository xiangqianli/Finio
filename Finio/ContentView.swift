import SwiftUI
import SwiftData

struct ContentView: View {
    @AppStorage("fo_selected_tab") private var selectedTab: Int = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            FODashboardView()
                .tabItem {
                    Label("概览", systemImage: "house.fill")
                }
                .tag(0)

            FOTransactionListView()
                .tabItem {
                    Label("消费", systemImage: "creditcard.fill")
                }
                .tag(1)

            FOInvestmentListView()
                .tabItem {
                    Label("投资", systemImage: "chart.line.uptrend.xyaxis")
                }
                .tag(2)

            FOMarketView()
                .tabItem {
                    Label("行情", systemImage: "chart.bar.fill")
                }
                .tag(3)

            FOAIInsightView()
                .tabItem {
                    Label("AI", systemImage: "sparkles")
                }
                .tag(4)

            FOSettingsView()
                .tabItem {
                    Label("设置", systemImage: "gearshape.fill")
                }
                .tag(5)
        }
        .tint(Color.foPrimary)
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [
            FOTransactionRecord.self,
            FOInvestmentRecord.self,
            FOWatchlistItem.self,
            FOMarketSnapshot.self
        ], inMemory: true)
}

