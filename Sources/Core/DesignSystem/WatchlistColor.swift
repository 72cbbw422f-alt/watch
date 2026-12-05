import SwiftUI

/// Shared Midnight Cinema palette used by every Watchlist surface.
enum WatchlistColor {
    static let background = Color(hex: 0x0D1726)
    static let backgroundElevated = Color(hex: 0x13243A)
    static let surface = Color(hex: 0x1A293A)
    static let surfaceElevated = Color(hex: 0x2A3B50)
    static let accent = Color(hex: 0xD49A68)
    static let accentPressed = Color(hex: 0xB77A4A)
    static let primaryText = Color(hex: 0xF2F6FA)
    static let secondaryText = Color(hex: 0xC0CCD9)
    static let mutedText = Color(hex: 0x91A2B5)
    static let warmHighlight = Color(hex: 0xE9B27F)
    static let steel = Color(hex: 0xB7C7D8)
    static let hairline = Color.white.opacity(0.09)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
