import SwiftUI
import SwiftData
import NukeUI

/// A dedicated home for upcoming episodes, premieres and series return tracking.
struct UpcomingView: View {
    @Query(sort: \\LibraryEntry.dateUpdated, order: .reverse) private var entries: [LibraryEntry]
    @AppStorage("watchlist.returnWatch.ids") private var returnWatchIDsRaw = ""
    @State private var searchText = ""

    private var returnWatchIDs: Set<Int> {
        Set(returnWatchIDsRaw.split(separator: ",").compactMap { Int($0) })
    }

    private var series: [LibraryEntry] {
        entries.filter { $0.mediaKind == "tv" || $0.mediaKind == "television" }
    }

    private var returningSeries: [LibraryEntry] {
        let ids = returnWatchIDs
        let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return series.filter { ids.contains($0.tmdbID) && (term.isEmpty || $0.title.localizedCaseInsensitiveContains(term)) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private var datedEpisodes: [LibraryEntry] {
        let ids = returnWatchIDs
        let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return series.filter { entry in
            guard !ids.contains(entry.tmdbID), let date = entry.nextEpisodeAirDate, !date.isEmpty else { return false }
            return term.isEmpty || entry.title.localizedCaseInsensitiveContains(term)
        }.sorted { ($0.nextEpisodeAirDate ?? "9999") < ($1.nextEpisodeAirDate ?? "9999") }
    }

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    sectionHeader("AVSNITT OCH PREMIÄRER", count: datedEpisodes.count)
                    if datedEpisodes.isEmpty {
                        emptySection("Inga kommande avsnitt med känt datum", symbol: "calendar")
                    } else {
                        LazyVStack(spacing: 14) {
                            ForEach(datedEpisodes) { entry in
                                NavigationLink(value: entry.mediaItem) {
                                    upcomingRow(entry, subtitle: entry.nextEpisodeCode ?? "Kommande avsnitt", detail: entry.nextEpisodeAirDate ?? "")
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    sectionHeader("SERIER VI VÄNTAR PÅ", count: returningSeries.count)
                    Text("Serier du vill följa även efter att senaste säsongen är färdigtittad. De ligger kvar här när nästa säsong ännu saknar premiärdatum.")
                        .font(.system(size: 11)).foregroundStyle(WatchlistColor.secondaryText)
                    if returningSeries.isEmpty {
                        emptySection("Lägg till serier här för att bevaka deras återkomst", symbol: "bell.badge")
                    } else {
                        LazyVStack(spacing: 14) {
                            ForEach(returningSeries) { entry in
                                NavigationLink(value: entry.mediaItem) {
                                    upcomingRow(entry, subtitle: "Bevakar nästa säsong", detail: entry.nextEpisodeAirDate ?? "Premiärdatum saknas")
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 48)
            }
        }
        .searchable(text: $searchText, prompt: "Sök bland kommande serier")
        .navigationDestination(for: MediaItem.self) { MediaDetailView(item: $0) }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("HÅLL KOLL PÅ FRAMTIDEN").font(.system(size: 9, weight: .bold)).tracking(2).foregroundStyle(WatchlistColor.accent)
            Text("Kommande").font(.system(size: 31, weight: .bold, design: .rounded)).tracking(-0.8).foregroundStyle(WatchlistColor.primaryText)
            Text("Nya avsnitt, premiärer och seriernas återkomst.").font(.system(size: 12)).foregroundStyle(WatchlistColor.secondaryText)
        }
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack {
            Text(title).font(.system(size: 10, weight: .bold)).tracking(1.2).foregroundStyle(WatchlistColor.accent)
            Spacer()
            Text(String(count)).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(WatchlistColor.mutedText)
        }
    }

    private func upcomingRow(_ entry: LibraryEntry, subtitle: String, detail: String) -> some View {
        HStack(spacing: 13) {
            Group {
                if let url = entry.mediaItem.posterURL {
                    LazyImage(url: url) { state in
                        if let image = state.image { image.resizable().scaledToFill() } else { posterPlaceholder }
                    }
                } else { posterPlaceholder }
            }.frame(width: 68, height: 98).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(WatchlistColor.primaryText).lineLimit(2)
                Text(subtitle).font(.system(size: 10, weight: .semibold)).foregroundStyle(WatchlistColor.accent)
                Text(detail).font(.system(size: 10)).foregroundStyle(WatchlistColor.secondaryText)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(WatchlistColor.mutedText)
        }.padding(11).background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private var posterPlaceholder: some View {
        RoundedRectangle(cornerRadius: 9).fill(WatchlistColor.surfaceElevated)
            .overlay(Image(systemName: "tv").foregroundStyle(WatchlistColor.mutedText))
    }

    private func emptySection(_ message: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(WatchlistColor.mutedText)
            Text(message).font(.system(size: 11)).foregroundStyle(WatchlistColor.secondaryText)
            Spacer(minLength: 0)
        }.padding(14).background(WatchlistColor.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
    }
}
