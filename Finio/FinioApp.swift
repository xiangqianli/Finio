//
//  FinioApp.swift
//  Finio
//
//  Created by 狄弘辉 on 2026/5/3.
//

import SwiftUI
import SwiftData

@main
struct FinioApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            FOTransactionRecord.self,
            FOInvestmentRecord.self,
            FOWatchlistItem.self,
            FOMarketSnapshot.self
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(sharedModelContainer)
    }
}
