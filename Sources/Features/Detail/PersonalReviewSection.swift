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
    let notes: String
    let onRatingChange: (Int?) -> Void
    let onNotesSave: (String) -> Void

    @State private var isRatingPickerPresented = false
    @State private var draftNotes = ""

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
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("MITT BETYG")
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(1.8)
                    .foregroundStyle(DetailPalette.secondaryText)
                Spacer()
                Text(rating == nil ? "DITT OMDÖME" : "SPARAT BETYG")
                    .font(.system(size: 8, weight: .heavy))
                    .tracking(1.2)
                    .foregroundStyle(Color(hex: 0xF29A55))
            }

            Button {
                isRatingPickerPresented = true
            } label: {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .center, spacing: 14) {
                        ZStack {
                            Circle().stroke(Color.white.opacity(0.10), lineWidth: 7)
                            Circle()
                                .trim(from: 0, to: CGFloat(rating ?? 0) / 10)
                                .stroke(
                                    AngularGradient(colors: [Color(hex: 0xFFD19A), Color(hex: 0xF08A3C), Color(hex: 0xFFD19A)], center: .center),
                                    style: StrokeStyle(lineWidth: 7, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                            VStack(spacing: 0) {
                                Text(rating.map(String.init) ?? "—")
                                    .font(.system(size: 27, weight: .black, design: .rounded))
                                    .foregroundStyle(DetailPalette.primaryText)
                                Text("/10")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(DetailPalette.secondaryText)
                            }
                        }
                        .frame(width: 68, height: 68)

                        VStack(alignment: .leading, spacing: 5) {
                            Text(rating == nil ? "Sätt ditt betyg" : ratingDescription)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(DetailPalette.primaryText)
                            Text(rating == nil ? "Hur bra var filmen eller serien?" : "Ditt personliga omdöme")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(DetailPalette.secondaryText)
                            Label("ÄNDRA BETYG", systemImage: "slider.horizontal.3")
                                .font(.system(size: 8, weight: .heavy))
                                .tracking(0.9)
                                .foregroundStyle(Color(hex: 0xF29A55))
                                .padding(.top, 2)
                        }
                        Spacer(minLength: 0)
                    }

                    HStack(alignment: .bottom, spacing: 5) {
                        ForEach(1...10, id: \.self) { value in
                            Capsule()
                                .fill(value <= (rating ?? 0)
                                      ? LinearGradient(colors: [Color(hex: 0xFFD19A), Color(hex: 0xE77D32)], startPoint: .top, endPoint: .bottom)
                                      : LinearGradient(colors: [DetailPalette.surfaceElevated, DetailPalette.surfaceElevated], startPoint: .top, endPoint: .bottom))
                                .frame(maxWidth: .infinity)
                                .frame(height: CGFloat(10 + value * 2))
                        }
                    }
                    .frame(height: 32, alignment: .bottom)
                }
                .padding(17)
                .background(
                    LinearGradient(colors: [Color(hex: 0x253C53), DetailPalette.surface, Color(hex: 0x101D2B)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 19, style: .continuous)
                )
                .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).stroke(Color(hex: 0xF29A55).opacity(0.28), lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Öppnar betygsväljaren")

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
                    .foregroundStyle(Color(hex: 0xF29A55))
                }
            }
            .padding(14)
            .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 13))
        }
        .onAppear { draftNotes = notes }
        .onChange(of: notes) { _, newValue in draftNotes = newValue }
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
                            .background(value == rating ? Color(hex: 0xF29A55) : DetailPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 13))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Betyg \(value) av 10")
                        .accessibilityAddTraits(value == rating ? .isSelected : [])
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
