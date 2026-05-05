import SwiftUI

// MARK: - Colors (hardcoded hex, no asset catalog — avoids ASSETCATALOG auto-symbol conflicts)
extension Color {
    // Primary coral palette
    static let foPrimary       = Color(red: 0.941, green: 0.361, blue: 0.361) // #F05C5C
    static let foPrimaryLight  = Color(red: 0.976, green: 0.627, blue: 0.478) // #F9A07A
    static let foGradientEnd   = Color(red: 0.961, green: 0.788, blue: 0.478) // #F5C97A
    // Accent blue
    static let foAccent        = Color(red: 0.290, green: 0.565, blue: 0.886) // #4A90E2
    static let foAccentDark    = Color(red: 0.145, green: 0.388, blue: 0.922) // #2563EB
    // Surface
    static let foBackground    = Color(red: 0.969, green: 0.973, blue: 0.980) // #F7F8FA
    static let foCard          = Color.white
    static let foBorder        = Color(red: 0.922, green: 0.922, blue: 0.922) // #EBEBEB
    // Text
    static let foTextPrimary   = Color(red: 0.102, green: 0.102, blue: 0.180) // #1A1A2E
    static let foTextSecondary = Color(red: 0.420, green: 0.447, blue: 0.502) // #6B7280
}

// MARK: - Gradients
enum FOGradient {
    static let primary = LinearGradient(
        colors: [.foPrimary, .foPrimaryLight],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let hero = LinearGradient(
        colors: [.foPrimary, .foPrimaryLight, .foGradientEnd],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let accent = LinearGradient(
        colors: [.foAccentDark, .foAccent],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
}
