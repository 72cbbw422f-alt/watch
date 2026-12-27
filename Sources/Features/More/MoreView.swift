import SwiftUI

struct MoreView: View {
    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 23) {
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
                        Text("Settings, reminders, and tools in one place.")
                            .font(.system(size: 12))
                            .foregroundStyle(WatchlistColor.secondaryText)
                    }
                    .padding(.horizontal, 20)

                    VStack(alignment: .leading, spacing: 10) {
                        sectionLabel("BEVAKNINGAR")
                        VStack(spacing: 9) {
                            NavigationLink {
                                NotificationSettingsView()
                            } label: {
                                moreRow(
                                    title: "Notifications",
                                    subtitle: "New episodes, seasons, and movie premieres",
                                    symbol: "bell.badge"
                                )
                            }
                            .buttonStyle(.plain)

                            NavigationLink {
                                PremiereCalendarView()
                            } label: {
                                moreRow(
                                    title: "Premiere Calendar",
                                    subtitle: "Upcoming movies and TV shows",
                                    symbol: "calendar.badge.clock"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)

                    VStack(alignment: .leading, spacing: 10) {
                        sectionLabel("KATALOG OCH BETYG")
                        VStack(spacing: 9) {
                            NavigationLink {
                                TMDBSettingsView()
                            } label: {
                                moreRow(
                                    title: "Movie and TV Database",
                                    subtitle: TMDBConfiguration.isConfigured ? "TMDB is connected" : "Connect TMDB",
                                    symbol: "film.stack"
                                )
                            }
                            .buttonStyle(.plain)

                            NavigationLink {
                                DiscoveryCountrySettingsView()
                            } label: {
                                moreRow(
                                    title: "Countries of Origin",
                                    subtitle: "Choose which countries to hide in Discover",
                                    symbol: "globe.europe.africa"
                                )
                            }
                            .buttonStyle(.plain)

                            NavigationLink {
                                MDBListSettingsView()
                            } label: {
                                moreRow(
                                    title: "Rating Sources",
                                    subtitle: MDBListConfiguration.isConfigured ? "Multiple rating sources are connected" : "IMDb, Trakt, Letterboxd, and more",
                                    symbol: "star.leadinghalf.filled"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)

                    VStack(alignment: .leading, spacing: 10) {
                        sectionLabel("APP OCH DATA")
                        VStack(spacing: 9) {
                            NavigationLink {
                                BackupSettingsView()
                            } label: {
                                moreRow(
                                    title: "Library and Backup",
                                    subtitle: "Import, export och lagringsdiagnostik",
                                    symbol: "externaldrive"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)

                    Text("WATCHLIST  •  MOVIES & TV")
                        .font(.system(size: 8, weight: .semibold))
                        .tracking(1.7)
                        .foregroundStyle(WatchlistColor.mutedText.opacity(0.65))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 9, weight: .bold))
            .tracking(1.6)
            .foregroundStyle(WatchlistColor.mutedText)
            .padding(.horizontal, 3)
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
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WatchlistColor.primaryText)
                Text(subtitle)
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(WatchlistColor.secondaryText)
                    .multilineTextAlignment(.leading)
            }

            Spacer(minLength: 4)

            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(WatchlistColor.mutedText)
        }
        .padding(13)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(WatchlistColor.hairline, lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct WatchlistBrandLockup: View {
    var body: some View {
        Image("WatchlistLogo")
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .accessibilityLabel("Watchlist – Movies, TV Shows, My List")
    }
}
