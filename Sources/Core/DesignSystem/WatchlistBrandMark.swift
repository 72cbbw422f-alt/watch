import SwiftUI

/// Compact SwiftUI rendering of the approved layered-collection brand symbol.
struct WatchlistBrandMark: View {
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                RoundedRectangle(cornerRadius: side * 0.28, style: .continuous)
                    .fill(WatchlistColor.backgroundElevated)
                RoundedRectangle(cornerRadius: side * 0.28, style: .continuous)
                    .stroke(WatchlistColor.steel.opacity(0.55), lineWidth: max(1, side * 0.025))
                RoundedRectangle(cornerRadius: side * 0.12, style: .continuous)
                    .fill(Color(hex: 0x173653))
                    .overlay(RoundedRectangle(cornerRadius: side * 0.12).stroke(WatchlistColor.steel.opacity(0.85), lineWidth: max(1, side * 0.035)))
                    .frame(width: side * 0.34, height: side * 0.59)
                    .rotationEffect(.degrees(-12))
                    .offset(x: -side * 0.17, y: -side * 0.04)
                RoundedRectangle(cornerRadius: side * 0.12, style: .continuous)
                    .fill(Color(hex: 0x10243A))
                    .overlay(alignment: .top) {
                        Circle().fill(WatchlistColor.warmHighlight).frame(width: side * 0.075, height: side * 0.075).offset(y: side * 0.13)
                    }
                    .overlay(RoundedRectangle(cornerRadius: side * 0.12).stroke(WatchlistColor.steel, lineWidth: max(1, side * 0.035)))
                    .frame(width: side * 0.35, height: side * 0.62)
                    .rotationEffect(.degrees(8))
                    .offset(x: side * 0.10, y: -side * 0.08)
                VStack(spacing: side * 0.075) {
                    ForEach(0..<3) { _ in
                        Capsule().fill(WatchlistColor.accent).frame(width: side * 0.34, height: max(1.5, side * 0.035))
                    }
                }
                .padding(.horizontal, side * 0.10)
                .padding(.vertical, side * 0.12)
                .background(Color(hex: 0x08182A), in: RoundedRectangle(cornerRadius: side * 0.10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: side * 0.10).stroke(WatchlistColor.steel, lineWidth: max(1, side * 0.035)))
                .offset(y: side * 0.23)
            }
            .frame(width: side, height: side)
        }
    }
}
