import SwiftUI

struct MoreView: View {
    @Binding var openPremieres: Bool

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
        .navigationDestination(isPresented: $openPremieres) {
            PremiereCalendarView()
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
        HStack(spacing: 12) {
            WatchlistBrandMark()
                .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 3) {
                Text("WATCHLIST")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .tracking(2.1)
                    .foregroundStyle(WatchlistColor.steel)
                Text("MOVIES  •  TV SHOWS  •  MY LIST")
                    .font(.system(size: 7, weight: .semibold))
                    .tracking(1.05)
                    .foregroundStyle(WatchlistColor.accent)
            }
        }
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Watchlist")
    }
}
