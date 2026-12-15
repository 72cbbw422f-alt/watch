import SwiftUI

/// Cinematic collection mark: layered title cards held by a silver folder,
/// with a warm-accent list panel in the foreground.
struct WatchlistBrandMark: View {
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                RoundedRectangle(cornerRadius: side * 0.27, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0x173B5D), Color(hex: 0x071426), Color(hex: 0x020914)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                RoundedRectangle(cornerRadius: side * 0.27, style: .continuous)
                    .stroke(WatchlistColor.steel.opacity(0.55), lineWidth: max(1, side * 0.025))

                // Three distinct cinematic title cards.
                RoundedRectangle(cornerRadius: side * 0.075, style: .continuous)
                    .fill(Color(hex: 0x142D47))
                    .overlay(alignment: .top) {
                        LinearGradient(colors: [Color(hex: 0x7895AF), .clear], startPoint: .top, endPoint: .bottom)
                            .clipShape(RoundedRectangle(cornerRadius: side * 0.075))
                    }
                    .overlay(RoundedRectangle(cornerRadius: side * 0.075).stroke(WatchlistColor.steel, lineWidth: max(1, side * 0.025)))
                    .frame(width: side * 0.30, height: side * 0.56)
                    .rotationEffect(.degrees(-13))
                    .offset(x: -side * 0.19, y: -side * 0.10)

                RoundedRectangle(cornerRadius: side * 0.075, style: .continuous)
                    .fill(
                        LinearGradient(colors: [Color(hex: 0xF0A45D), Color(hex: 0x294D70), Color(hex: 0x071426)], startPoint: .top, endPoint: .bottom)
                    )
                    .overlay(alignment: .top) {
                        Circle()
                            .fill(Color(hex: 0xFFD49B).opacity(0.9))
                            .frame(width: side * 0.12, height: side * 0.12)
                            .blur(radius: side * 0.012)
                            .offset(y: side * 0.13)
                    }
                    .overlay(RoundedRectangle(cornerRadius: side * 0.075).stroke(WatchlistColor.steel, lineWidth: max(1, side * 0.027)))
                    .frame(width: side * 0.34, height: side * 0.61)
                    .rotationEffect(.degrees(3))
                    .offset(x: -side * 0.015, y: -side * 0.12)

                RoundedRectangle(cornerRadius: side * 0.075, style: .continuous)
                    .fill(Color(hex: 0x10243A))
                    .overlay(alignment: .top) {
                        LinearGradient(colors: [Color(hex: 0x526E88), .clear], startPoint: .top, endPoint: .bottom)
                            .clipShape(RoundedRectangle(cornerRadius: side * 0.075))
                    }
                    .overlay(RoundedRectangle(cornerRadius: side * 0.075).stroke(WatchlistColor.steel, lineWidth: max(1, side * 0.025)))
                    .frame(width: side * 0.29, height: side * 0.55)
                    .rotationEffect(.degrees(12))
                    .offset(x: side * 0.18, y: -side * 0.08)

                // Continuous metallic collection folder.
                RoundedRectangle(cornerRadius: side * 0.13, style: .continuous)
                    .trim(from: 0.02, to: 0.98)
                    .stroke(
                        LinearGradient(colors: [Color.white, WatchlistColor.steel, Color(hex: 0x607A92), Color.white],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        style: StrokeStyle(lineWidth: max(3, side * 0.075), lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: side * 0.82, height: side * 0.39)
                    .rotationEffect(.degrees(-4))
                    .offset(y: side * 0.19)

                // Foreground list panel with three warm metallic rows.
                RoundedRectangle(cornerRadius: side * 0.075, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x203D59), Color(hex: 0x07182A)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: side * 0.075).stroke(WatchlistColor.steel, lineWidth: max(1.5, side * 0.025)))
                    .frame(width: side * 0.46, height: side * 0.40)
                    .rotationEffect(.degrees(-7))
                    .overlay {
                        VStack(spacing: side * 0.065) {
                            ForEach(0..<3) { index in
                                HStack(spacing: side * 0.045) {
                                    RoundedRectangle(cornerRadius: side * 0.025)
                                        .fill(index < 2 ? WatchlistColor.accent : Color(hex: 0x536A80))
                                        .frame(width: side * 0.075, height: side * 0.075)
                                    Capsule()
                                        .fill(LinearGradient(colors: [Color(hex: 0xE8A15F), WatchlistColor.steel], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: side * 0.21, height: max(2, side * 0.025))
                                }
                            }
                        }
                        .rotationEffect(.degrees(-7))
                    }
                    .rotationEffect(.degrees(-7))
                    .offset(x: side * 0.12, y: side * 0.23)

                RoundedRectangle(cornerRadius: side * 0.27, style: .continuous)
                    .stroke(Color(hex: 0x9CC8EC).opacity(0.22), lineWidth: max(1, side * 0.012))
            }
            .frame(width: side, height: side)
            .shadow(color: Color(hex: 0xE88B3D).opacity(0.22), radius: side * 0.12, y: side * 0.08)
        }
        .accessibilityLabel("Watchlist – personlig filmsamling")
    }
}
