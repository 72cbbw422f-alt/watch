import SwiftUI

struct MoreView: View {
    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 26) {
                    WatchlistBrandLockup()
                        .padding(.top, 14)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("DITT WATCHLIST")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(2.2)
                            .foregroundStyle(WatchlistColor.accent)
                        Text("More")
                            .font(.system(size: 32, weight: .semibold, design: .rounded))
                            .foregroundStyle(WatchlistColor.primaryText)
                    }
                    .padding(.horizontal, 20)

                    VStack(spacing: 10) {
                        NavigationLink {
                            PremiereCalendarView()
                        } label: {
                            moreRow(
                                title: "Premiärer",
                                subtitle: "Kommande filmer och serier",
                                symbol: "calendar.badge.clock"
                            )
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            BackupSettingsView()
                        } label: {
                            moreRow(
                                title: "Profil",
                                subtitle: "Säkerhetskopiering och inställningar",
                                symbol: "person.crop.circle"
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 18)

                    Text("WATCHLIST  •  MOVIES & TV")
                        .font(.system(size: 8, weight: .semibold))
                        .tracking(1.7)
                        .foregroundStyle(WatchlistColor.mutedText.opacity(0.65))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 10)
                        .padding(.bottom, 24)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func moreRow(title: String, subtitle: String, symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(WatchlistColor.accent)
                .frame(width: 44, height: 44)
                .background(WatchlistColor.backgroundElevated, in: RoundedRectangle(cornerRadius: 13))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(WatchlistColor.primaryText)
                Text(subtitle)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(WatchlistColor.secondaryText)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(WatchlistColor.mutedText)
        }
        .padding(14)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(WatchlistColor.hairline, lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
    }
}

private struct WatchlistBrandLockup: View {
    var body: some View {
        VStack(spacing: 10) {
            WatchlistBrandMark()
                .frame(width: 132, height: 132)
                .shadow(color: Color(hex: 0x4DA8E8).opacity(0.20), radius: 18, y: 0)

            VStack(spacing: 5) {
                Text("WATCHLIST")
                    .font(.system(size: 29, weight: .medium, design: .serif))
                    .tracking(2.8)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.white, WatchlistColor.steel, Color(hex: 0xA7B9C9)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                HStack(spacing: 8) {
                    Capsule().fill(WatchlistColor.accent).frame(width: 22, height: 1)
                    Text("FILM  •  SERIER  •  MIN LISTA")
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .tracking(2.0)
                        .foregroundStyle(WatchlistColor.secondaryText)
                    Capsule().fill(WatchlistColor.accent).frame(width: 22, height: 1)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Watchlist – Film, serier, min lista")
    }
}
