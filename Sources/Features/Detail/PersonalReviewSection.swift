import SwiftUI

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
                .foregroundStyle(WatchlistColor.accent)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Mitt betyg")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text(ratingDescription)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(WatchlistColor.secondaryText)
                    }
                    Spacer()
                    VStack(spacing: 1) {
                        Text(rating.map(String.init) ?? "—")
                            .font(.system(size: 31, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                            .foregroundStyle(WatchlistColor.accent)
                        Text("/ 10")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(WatchlistColor.mutedText)
                    }
                }

                HStack(spacing: 4) {
                    ForEach(1...10, id: \.self) { value in
                        Capsule()
                            .fill((rating ?? 0) >= value ? WatchlistColor.accent : WatchlistColor.surfaceElevated)
                            .frame(height: 5)
                    }
                }

                HStack(spacing: 0) {
                    ForEach(1...10, id: \.self) { value in
                        Button {
                            onRatingChange(rating == value ? nil : value)
                        } label: {
                            Text("\(value)")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(rating == value ? WatchlistColor.background : WatchlistColor.secondaryText)
                                .frame(maxWidth: .infinity)
                                .frame(height: 34)
                                .background(rating == value ? WatchlistColor.accent : WatchlistColor.surfaceElevated, in: RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Betyg \(value) av 10")
                        .accessibilityHint(rating == value ? "Tryck igen för att ta bort betyget" : "Sätt ditt personliga betyg")
                        .accessibilityAddTraits(rating == value ? .isSelected : [])
                    }
                }
            }
            .padding(14)
            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 13))

            VStack(alignment: .leading, spacing: 9) {
                Text("Mina anteckningar")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WatchlistColor.primaryText)

                TextEditor(text: $draftNotes)
                    .scrollContentBackground(.hidden)
                    .font(.system(size: 12))
                    .foregroundStyle(WatchlistColor.primaryText)
                    .frame(minHeight: 92)
                    .padding(8)
                    .background(WatchlistColor.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))

                HStack {
                    Spacer()
                    Button("Spara anteckning") {
                        onNotesSave(draftNotes.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WatchlistColor.accent)
                }
            }
            .padding(14)
            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 13))
        }
        .onAppear { draftNotes = notes }
        .onChange(of: notes) { _, newValue in draftNotes = newValue }
    }
}
