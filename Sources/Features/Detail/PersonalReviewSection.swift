import SwiftUI

enum DetailPalette {
    static let background = WatchlistColor.background
    static let surface = WatchlistColor.surface
    static let surfaceElevated = WatchlistColor.surfaceElevated
    static let primaryText = WatchlistColor.primaryText
    static let secondaryText = WatchlistColor.secondaryText
    static let mutedText = WatchlistColor.mutedText
    static let hairline = WatchlistColor.hairline
    static let accent = WatchlistColor.steel
}

struct PersonalReviewSection: View {
    let rating: Int?
    let onRatingChange: (Int?) -> Void

    @State private var isRatingPickerPresented = false

    private var ratingDescription: String {
        guard let rating else { return "Sätt ditt personliga betyg" }
        switch rating {
        case 1...2: return "Inte alls för mig"
        case 3...4: return "Under förväntan"
        case 5...6: return "Helt okej"
        case 7...8: return "Riktigt bra"
        default: return "En favorit! ✨"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("MITT BETYG")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.7)
                .foregroundStyle(DetailPalette.accent)

            Button {
                isRatingPickerPresented = true
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "star.circle.fill")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(DetailPalette.accent)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(rating == nil ? "Sätt ditt betyg" : ratingDescription)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DetailPalette.primaryText)
                        Text("Ditt personliga omdöme")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(DetailPalette.secondaryText)
                    }
                    Spacer()
                    Text(rating.map(String.init) ?? "—")
                        .font(.system(size: 29, weight: .bold, design: .rounded))
                        .foregroundStyle(DetailPalette.accent)
                    Text("/10")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(DetailPalette.mutedText)
                }
                .padding(16)
                .background(LinearGradient(colors: [DetailPalette.surfaceElevated, DetailPalette.surface], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(DetailPalette.accent.opacity(0.22), lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öppnar betygsväljaren")
        }
        .sheet(isPresented: $isRatingPickerPresented) {
            VStack(alignment: .leading, spacing: 17) {
                Text("Ditt betyg")
                    .font(.system(size: 21, weight: .bold, design: .serif))
                    .foregroundStyle(DetailPalette.primaryText)
                Text("Välj ett betyg från 1 till 10")
                    .font(.system(size: 12))
                    .foregroundStyle(DetailPalette.secondaryText)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 5), spacing: 10) {
                    ForEach(1...10, id: \.self) { value in
                        Button {
                            onRatingChange(value)
                            isRatingPickerPresented = false
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: value <= (rating ?? 0) ? "star.fill" : "star")
                                    .font(.system(size: 16, weight: .semibold))
                                Text("\(value)")
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(value == rating ? DetailPalette.background : DetailPalette.primaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(value == rating ? DetailPalette.accent : DetailPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 13))
                        }
                        .buttonStyle(.plain)
                    }
                }
                if rating != nil {
                    Button("Ta bort mitt betyg", role: .destructive) {
                        onRatingChange(nil)
                        isRatingPickerPresented = false
                    }
                    .font(.system(size: 12, weight: .semibold))
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(DetailPalette.background.ignoresSafeArea())
            .presentationDetents([.height(330)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(26)
        }
    }
}
