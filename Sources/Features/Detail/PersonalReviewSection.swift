import SwiftUI

/// Cool, restrained palette reserved for the redesigned media detail experience.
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
    let notes: String
    let onRatingChange: (Int?) -> Void
    let onNotesSave: (String) -> Void

    @State private var draftNotes = ""

    private var ratingDescription: String {
        guard let rating else { return "Ditt personliga omdöme" }
        switch rating {
        case 1...2: return "Inte alls för mig"
        case 3...4: return "Under förväntan"
        case 5...6: return "Helt okej"
        case 7...8: return "Riktigt bra"
        default: return "En favorit! ✨"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("MINA OMDÖMEN")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.7)
                .foregroundStyle(DetailPalette.accent)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Mitt betyg")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DetailPalette.primaryText)
                        Text(ratingDescription)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(DetailPalette.secondaryText)
                    }
                    Spacer()
                    VStack(spacing: 1) {
                        Text(rating.map(String.init) ?? "—")
                            .font(.system(size: 31, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                            .foregroundStyle(DetailPalette.accent)
                        Text("/ 10")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(DetailPalette.mutedText)
                    }
                }

                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(1...10, id: \.self) { value in
                        Button {
                            onRatingChange(rating == value ? nil : value)
                        } label: {
                            VStack(spacing: 5) {
                                Spacer(minLength: 0)
                                Capsule()
                                    .fill((rating ?? 0) >= value ? DetailPalette.accent : DetailPalette.surfaceElevated)
                                    .frame(height: CGFloat(9 + value * 3))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Betyg \(value) av 10")
                        .accessibilityHint(rating == value ? "Tryck igen för att ta bort betyget" : "Sätt ditt personliga betyg")
                        .accessibilityAddTraits(rating == value ? .isSelected : [])
                    }
                }
                .padding(.top, 3)
            }
            .padding(14)
            .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 13))

            VStack(alignment: .leading, spacing: 9) {
                Text("Mina anteckningar")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DetailPalette.primaryText)

                TextEditor(text: $draftNotes)
                    .scrollContentBackground(.hidden)
                    .font(.system(size: 12))
                    .foregroundStyle(DetailPalette.primaryText)
                    .frame(minHeight: 92)
                    .padding(8)
                    .background(DetailPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))

                HStack {
                    Spacer()
                    Button("Spara anteckning") {
                        onNotesSave(draftNotes.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DetailPalette.accent)
                }
            }
            .padding(14)
            .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 13))
        }
        .onAppear { draftNotes = notes }
        .onChange(of: notes) { _, newValue in draftNotes = newValue }
    }
}
