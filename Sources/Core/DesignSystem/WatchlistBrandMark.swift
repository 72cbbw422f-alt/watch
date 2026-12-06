import SwiftUI

/// Minimal Watchlist monogram used consistently in the app header and identity.
struct WatchlistBrandMark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x203A55), Color(hex: 0x071426)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(WatchlistColor.steel.opacity(0.42), lineWidth: 1)
            Text("W")
                .font(.system(size: 37, weight: .black, design: .rounded))
                .tracking(-3)
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color(hex: 0xF5F7FA), WatchlistColor.steel, Color(hex: 0xA9BACB)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: .black.opacity(0.28), radius: 3, y: 2)
                .offset(x: -1, y: -1)
            Circle()
                .fill(WatchlistColor.accent)
                .frame(width: 6, height: 6)
                .overlay(Circle().stroke(Color(hex: 0x071426), lineWidth: 1))
                .offset(x: 15, y: 14)
        }
        .accessibilityLabel("Watchlist")
    }
}
