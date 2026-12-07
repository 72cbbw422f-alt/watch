import SwiftUI
import SwiftData
import NukeUI

private struct ViewingSummary {
    let total: Int
    let countsBySeries: [Int: Int]
    let latestBySeries: [Int: EpisodeWatchEvent]
}

struct ProgressDashboardView: View {
    @Query(sort: \LibraryEntry.dateUpdated, order: .reverse) private var entries: [LibraryEntry]
    @Query(filter: #Predicate<EpisodeProgress> { $0.isWatched }) private var episodeProgress: [EpisodeProgress]
    @Query(sort: \EpisodeWatchEvent.watchedAt, order: .reverse) private var episodeWatchEvents: [EpisodeWatchEvent]
    @State private var selectedFilter = ProgressFilter.watching
    @State private var searchText = ""
    @State private var sortByTitle = false

    private var seriesEntries: [LibraryEntry] {
        entries.filter { $0.mediaKind == "tv" || $0.mediaKind == "television" }
    }

    private var filteredEntries: [LibraryEntry] {
        let matching = seriesEntries.filter { entry in
            let matchesFilter: Bool
            switch selectedFilter {
            case .watching: matchesFilter = entry.status == .watching
            case .planned: matchesFilter = entry.status == .wantToWatch
            case .watched: matchesFilter = entry.status == .watched
            }
            let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            return matchesFilter && (term.isEmpty || entry.title.localizedCaseInsensitiveContains(term))
        }
        if sortByTitle {
            return matching.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
        return matching.sorted { $0.dateUpdated > $1.dateUpdated }
    }

    // Build all progress lookups in one pass over each source collection.
    // The immutable event log is authoritative; EpisodeProgress fills legacy gaps.
    private func makeViewingSummary() -> ViewingSummary {
        var uniqueEpisodeIDs = Set<String>()
        var countsBySeries: [Int: Int] = [:]
        var latestBySeries: [Int: EpisodeWatchEvent] = [:]

        for event in episodeWatchEvents {
            if latestBySeries[event.seriesID] == nil {
                latestBySeries[event.seriesID] = event
            }
            if uniqueEpisodeIDs.insert(event.episodeStableID).inserted {
                countsBySeries[event.seriesID, default: 0] += 1
            }
        }

        for progress in episodeProgress where uniqueEpisodeIDs.insert(progress.stableID).inserted {
            countsBySeries[progress.seriesID, default: 0] += 1
        }

        return ViewingSummary(
            total: uniqueEpisodeIDs.count,
            countsBySeries: countsBySeries,
            latestBySeries: latestBySeries
        )
    }

    var body: some View {
        // Derive each library collection once per render. The former computed-view
        // properties repeatedly filtered and sorted the same SwiftData query results.
        let series = entries.filter { $0.mediaKind == "tv" || $0.mediaKind == "television" }
        let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = series.filter { entry in
            let matchesStatus: Bool
            switch selectedFilter {
            case .watching: matchesStatus = entry.status == .watching
            case .planned: matchesStatus = entry.status == .wantToWatch
            case .watched: matchesStatus = entry.status == .watched
            }
            return matchesStatus && (term.isEmpty || entry.title.localizedCaseInsensitiveContains(term))
        }
        let visibleEntries = matching.sorted {
            sortByTitle
                ? $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                : $0.dateUpdated > $1.dateUpdated
        }
        let watchingCount = series.filter { $0.status == .watching }.count
        let plannedCount = series.filter { $0.status == .wantToWatch }.count
        let watchedCount = series.filter { $0.status == .watched }.count
        let viewingSummary = makeViewingSummary()
        let watchedCounts = viewingSummary.countsBySeries
        let latestWatched = viewingSummary.latestBySeries
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    header(seriesCount: series.count)
                    summary(watching: watchingCount, watchedEpisodes: viewingSummary.total, planned: plannedCount)
                    filterBar(watching: watchingCount, planned: plannedCount, watched: watchedCount)
                    listControls(count: visibleEntries.count)
                    if visibleEntries.isEmpty {
                        emptyState
                    } else {
                        LazyVStack(spacing: 17) {
                            ForEach(visibleEntries) { entry in
                                NavigationLink(value: entry.mediaItem) {
                                    ProgressSeriesRow(
                                        entry: entry,
                                        watchedCount: watchedCounts[entry.tmdbID, default: 0],
                                        latestWatchedEpisode: latestWatched[entry.tmdbID]
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                }
                .padding(.top, 22)
                .padding(.bottom, 40)
            }
        }
        .searchable(text: $searchText, prompt: "Sök bland dina serier")
        .navigationDestination(for: MediaItem.self) { item in
            MediaDetailView(item: item)
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func header(seriesCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("DIN TITTNING")
                .font(.system(size: 9, weight: .bold))
                .tracking(2)
                .foregroundStyle(WatchlistColor.accent)
            Text("Progress")
                .font(.system(size: 31, weight: .bold, design: .rounded))
                .tracking(-0.8)
                .foregroundStyle(WatchlistColor.primaryText)
            Text("\(seriesCount) serier i biblioteket")
                .font(.system(size: 12))
                .foregroundStyle(WatchlistColor.secondaryText)

            HStack(spacing: 10) {
                NavigationLink {
                    WatchStatsView()
                } label: {
                    Label("Årsöversikt", systemImage: "chart.bar.xaxis")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WatchlistColor.accent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.plain)

                NavigationLink {
                    EpisodeHistoryView()
                } label: {
                    Label("Historik", systemImage: "clock.arrow.circlepath")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WatchlistColor.accent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
    }

    private func summary(watching: Int, watchedEpisodes: Int, planned: Int) -> some View {
        HStack(spacing: 0) {
            metric(value: watching, label: "PÅGÅR")
            Rectangle().fill(WatchlistColor.hairline).frame(width: 1, height: 34)
            metric(value: watchedEpisodes, label: "SEDDA AVSNITT")
            Rectangle().fill(WatchlistColor.hairline).frame(width: 1, height: 34)
            metric(value: planned, label: "VILL SE")
        }
        .padding(.vertical, 15)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15))
        .padding(.horizontal, 20)
    }

    private func metric(value: Int, label: String) -> some View {
        VStack(spacing: 5) {
            Text("\(value)")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(WatchlistColor.primaryText)
                .contentTransition(.numericText())
            Text(label)
                .font(.system(size: 8, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(WatchlistColor.mutedText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }

    private func listControls(count: Int) -> some View {
        HStack {
            Text("\(count) SERIER")
                .font(.system(size: 9, weight: .bold))
                .tracking(1)
                .foregroundStyle(WatchlistColor.mutedText)
            Spacer()
            Menu {
                Button {
                    sortByTitle = false
                } label: {
                    Label("Senast uppdaterade", systemImage: sortByTitle ? "clock" : "checkmark")
                }
                Button {
                    sortByTitle = true
                } label: {
                    Label("Titel A–Ö", systemImage: sortByTitle ? "checkmark" : "textformat")
                }
            } label: {
                Label(sortByTitle ? "Titel A–Ö" : "Senast uppdaterade", systemImage: "arrow.up.arrow.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(WatchlistColor.accent)
            }
        }
        .padding(.horizontal, 20)
    }

    private func filterBar(watching: Int, planned: Int, watched: Int) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ProgressFilter.allCases) { filter in
                    Button {
                        selectedFilter = filter
                    } label: {
                        HStack(spacing: 6) {
                            Text(filter.title)
                            Text("\(count(for: filter, watching: watching, planned: planned, watched: watched))")
                                .foregroundStyle(selectedFilter == filter ? WatchlistColor.primaryText.opacity(0.75) : WatchlistColor.mutedText)
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(selectedFilter == filter ? filter.accentColor : WatchlistColor.secondaryText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(selectedFilter == filter ? filter.accentColor.opacity(0.13) : Color.clear, in: Capsule())
                        .overlay(Capsule().stroke(selectedFilter == filter ? filter.accentColor.opacity(0.72) : WatchlistColor.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func count(for filter: ProgressFilter, watching: Int, planned: Int, watched: Int) -> Int {
        switch filter {
        case .watching: watching
        case .planned: planned
        case .watched: watched
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "play.rectangle")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(WatchlistColor.accent)
            Text("Inga serier här ännu")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText)
            Text("Serier du lägger till i biblioteket visas här med sin avsnittsprogress.")
                .font(.system(size: 12))
                .foregroundStyle(WatchlistColor.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
        .padding(.vertical, 60)
    }
}

private enum ProgressFilter: String, CaseIterable, Identifiable {
    case watching, planned, watched
    var id: String { rawValue }
    var title: String {
        switch self {
        case .watching: "Pågår"
        case .planned: "Vill se"
        case .watched: "Sedda"
        }
    }

    var accentColor: Color {
        switch self {
        case .watching: Color(hex: 0x58B7A0)
        case .planned: Color(hex: 0xD6B15E)
        case .watched: Color(hex: 0x79B96A)
        }
    }
}

private struct ProgressSeriesRow: View {
    let entry: LibraryEntry
    let watchedCount: Int
    let latestWatchedEpisode: EpisodeWatchEvent?

    private var total: Int? { entry.episodeTotalCount }

    private static var todayISODate: String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: .now)
    }
    private var fraction: Double {
        guard let total, total > 0 else { return 0 }
        return min(Double(watchedCount) / Double(total), 1)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            poster
            VStack(alignment: .leading, spacing: 8) {
                Text(entry.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WatchlistColor.primaryText)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(entry.status.title.uppercased())
                    if let year = entry.releaseDate?.prefix(4), !year.isEmpty {
                        Text("·")
                        Text(String(year))
                    }
                }
                .font(.system(size: 8, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(WatchlistColor.mutedText)

                if let total, total > 0 {
                    ProgressView(value: fraction)
                        .tint(WatchlistColor.accent)
                        .background(WatchlistColor.surfaceElevated)
                    Text("\(watchedCount) av \(total) avsnitt · \(Int(fraction * 100)) %")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(WatchlistColor.secondaryText)
                } else if watchedCount > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(watchedCount) sedda avsnitt")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(WatchlistColor.secondaryText)
                        if let latestWatchedEpisode {
                            Text("Senast: S\(String(format: "%02d", latestWatchedEpisode.seasonNumber)):E\(String(format: "%02d", latestWatchedEpisode.episodeNumber)) · \(latestWatchedEpisode.episodeTitle)")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(WatchlistColor.accent)
                                .lineLimit(1)
                        }
                    }
                } else {
                    Text("Ingen avsnittsprogress registrerad")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(WatchlistColor.secondaryText)
                }
                if let nextCode = entry.nextEpisodeCode {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill").foregroundStyle(WatchlistColor.accent)
                        Text("Nästa: \(nextCode)").foregroundStyle(WatchlistColor.primaryText)
                        if let date = entry.nextEpisodeAirDate, !date.isEmpty {
                            Text("· \(date)").foregroundStyle(WatchlistColor.mutedText)
                            Text(date <= Self.todayISODate ? "DATUM PASSERAT" : "VÄNTAR")
                                .foregroundStyle(date <= Self.todayISODate ? WatchlistColor.accent : WatchlistColor.mutedText)
                        }
                    }
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(WatchlistColor.mutedText)
                .padding(.top, 4)
        }
        .padding(.vertical, 5)
    }

    private var poster: some View {
        Group {
            if let url = entry.mediaItem.posterURL {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else if state.error != nil {
                        artworkLoadFailurePlaceholder
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: 78, height: 112)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var artworkLoadFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(WatchlistColor.surfaceElevated)
            .overlay(Image(systemName: "tv").foregroundStyle(WatchlistColor.mutedText))
    }
}
