import SwiftUI
import SwiftData

private struct WatchSeriesStat: Identifiable {
    let id: Int
    let title: String
    let count: Int
}


private struct WatchStatsSnapshot {
    var years: [Int] = []
    var totalEvents = 0
    var uniqueEpisodes = 0
    var uniqueMovies = 0
    var rewatchEvents = 0
    var monthlyCounts = Array(repeating: 0, count: 12)
    var topSeries: [WatchSeriesStat] = []
    var topMovies: [(id: Int, title: String, count: Int)] = []
}

struct WatchStatsView: View {
    @Query(sort: \EpisodeWatchEvent.watchedAt, order: .reverse)
    private var events: [EpisodeWatchEvent]
    @Query(sort: \MovieWatchEvent.watchedAt, order: .reverse)
    private var movieEvents: [MovieWatchEvent]
    @Query private var entries: [LibraryEntry]
    @State private var selectedYear = Calendar.current.component(.year, from: .now)

    private let calendar: Calendar = {
        var value = Calendar.current
        value.locale = Locale(identifier: "en_001")
        return value
    }()
    private let monthSymbols: [String] = {
        var value = Calendar.current
        value.locale = Locale(identifier: "en_001")
        return value.monthSymbols
    }()

    @State private var snapshot = WatchStatsSnapshot()

    init() {
        // The annual dashboard only needs series names for its top-series list.
        // Avoid observing and fingerprinting every movie entry in a large library.
        _entries = Query(filter: #Predicate<LibraryEntry> {
            $0.mediaKind == "tv" || $0.mediaKind == "television"
        })
    }

    private var years: [Int] { snapshot.years }
    private var uniqueMovies: Int { snapshot.uniqueMovies }
    private var uniqueEpisodes: Int { snapshot.uniqueEpisodes }
    private var rewatchEvents: Int { snapshot.rewatchEvents }
    private var monthlyCounts: [Int] { snapshot.monthlyCounts }
    private var topSeries: [WatchSeriesStat] { snapshot.topSeries }
    private var topMovies: [(id: Int, title: String, count: Int)] { snapshot.topMovies }
    private var maxMonthlyCount: Int { max(monthlyCounts.max() ?? 0, 1) }

    private var mostActiveMonth: String? {
        guard let index = WatchStatisticsCalculator.mostActiveMonthIndex(monthlyCounts) else { return nil }
        return monthSymbols[index].capitalized
    }

    private var averagePerActiveMonth: Double {
        WatchStatisticsCalculator.averagePerActiveMonth(monthlyCounts)
    }

    // Count-only observers miss replacements where one history row is removed
    // and another is inserted in the same transaction. Fingerprint stable IDs
    // and displayed metadata without allocating a large joined string.
    private var snapshotIdentity: Int {
        var hasher = Hasher()
        for event in events {
            hasher.combine(event.id)
            hasher.combine(event.watchedAt)
            hasher.combine(event.seriesID)
            hasher.combine(event.seasonNumber)
            hasher.combine(event.episodeNumber)
        }
        for event in movieEvents {
            hasher.combine(event.id)
            hasher.combine(event.watchedAt)
            hasher.combine(event.tmdbID)
            hasher.combine(event.title)
        }
        for entry in entries {
            hasher.combine(entry.tmdbID)
            hasher.combine(entry.mediaKind)
            hasher.combine(entry.title)
        }
        return hasher.finalize()
    }

    private func refreshSnapshot() {
        var yearSet = Set<Int>()
        var selectedEpisodes: [EpisodeWatchEvent] = []
        var selectedMovies: [MovieWatchEvent] = []

        for event in events {
            let year = calendar.component(.year, from: event.watchedAt)
            yearSet.insert(year)
            if year == selectedYear { selectedEpisodes.append(event) }
        }
        for event in movieEvents {
            let year = calendar.component(.year, from: event.watchedAt)
            yearSet.insert(year)
            if year == selectedYear { selectedMovies.append(event) }
        }

        let uniqueEpisodeCount = WatchStatisticsCalculator.uniqueEpisodeCount(
            events: selectedEpisodes,
            identity: \.episodeStableID
        )
        let uniqueMovieCount = WatchStatisticsCalculator.uniqueMovieCount(
            events: selectedMovies,
            identity: \.tmdbID
        )
        let monthly = WatchStatisticsCalculator.monthlyCounts(
            episodeEvents: selectedEpisodes,
            movieEvents: selectedMovies,
            watchedAt: \.watchedAt,
            movieWatchedAt: \.watchedAt,
            calendar: calendar
        )
        let names = Dictionary(
            entries.map { ($0.tmdbID, $0.title) },
            uniquingKeysWith: { first, _ in first }
        )
        // Count top titles directly instead of retaining a temporary array
        // of every event in each group. Queries are newest-first, so the first
        // movie title encountered remains the same title used by the old logic.
        var seriesCounts: [Int: Int] = [:]
        seriesCounts.reserveCapacity(min(selectedEpisodes.count, 512))
        for event in selectedEpisodes {
            seriesCounts[event.seriesID, default: 0] += 1
        }
        let series = seriesCounts.map { id, count in
            WatchSeriesStat(id: id, title: names[id] ?? "TV Show", count: count)
        }.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }.prefix(5).map { $0 }

        var movieCounts: [Int: Int] = [:]
        var movieTitles: [Int: String] = [:]
        movieCounts.reserveCapacity(min(selectedMovies.count, 512))
        movieTitles.reserveCapacity(min(selectedMovies.count, 512))
        for event in selectedMovies {
            movieCounts[event.tmdbID, default: 0] += 1
            if movieTitles[event.tmdbID] == nil {
                movieTitles[event.tmdbID] = event.title
            }
        }
        let movies = movieCounts.map { id, count in
            (id: id, title: movieTitles[id] ?? "Movie", count: count)
        }.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }.prefix(5).map { $0 }

        snapshot = WatchStatsSnapshot(
            years: yearSet.sorted(by: >),
            totalEvents: selectedEpisodes.count + selectedMovies.count,
            uniqueEpisodes: uniqueEpisodeCount,
            uniqueMovies: uniqueMovieCount,
            rewatchEvents:
                WatchStatisticsCalculator.additionalViewingCount(
                    allEvents: events,
                    selectedEvents: selectedEpisodes,
                    identity: \.episodeStableID,
                    watchedAt: \.watchedAt,
                    stableID: { $0.id.uuidString }
                ) +
                WatchStatisticsCalculator.additionalViewingCount(
                    allEvents: movieEvents,
                    selectedEvents: selectedMovies,
                    identity: { String($0.tmdbID) },
                    watchedAt: \.watchedAt,
                    stableID: { $0.id.uuidString }
                ),
            monthlyCounts: monthly,
            topSeries: Array(series),
            topMovies: Array(movies)
        )
    }

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if snapshot.years.isEmpty {
                        emptyState
                    } else {
                        metrics
                        viewingInsights
                        monthlySection
                        topSeriesSection
                        topMoviesSection
                        Text("Statistics are based on logged movie viewings and episode events. Each rewatch counts as a separate session. Older progress entries without a history event are not included.")
                            .font(.system(size: 10))
                            .foregroundStyle(WatchlistColor.mutedText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(20)
                .padding(.bottom, 36)
            }
        }
        .navigationTitle("Year in Review")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: snapshotIdentity) {
            refreshSnapshot()
            if !years.contains(selectedYear), let latest = years.first {
                selectedYear = latest
            }
        }
        .onChange(of: selectedYear) { refreshSnapshot() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("YOUR VIEWING HISTORY")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.8)
                .foregroundStyle(WatchlistColor.accent)
            HStack(alignment: .center) {
                Text("Year in Review")
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .foregroundStyle(WatchlistColor.primaryText)
                Spacer()
                Menu {
                    ForEach(years, id: \.self) { year in
                        Button(String(year)) { selectedYear = year }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(String(selectedYear))
                        Image(systemName: "chevron.down")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WatchlistColor.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(WatchlistColor.surface, in: Capsule())
                }
            }
        }
    }

    private var metrics: some View {
        HStack(spacing: 0) {
            metric(value: snapshot.totalEvents, label: "SESSIONS")
            Rectangle().fill(WatchlistColor.hairline).frame(width: 1, height: 36)
            metric(value: uniqueEpisodes, label: "UNIQUE EPISODES")
            Rectangle().fill(WatchlistColor.hairline).frame(width: 1, height: 36)
            metric(value: uniqueMovies, label: "UNIQUE MOVIES")
            Rectangle().fill(WatchlistColor.hairline).frame(width: 1, height: 36)
            metric(value: rewatchEvents, label: "REWATCHES")
        }
        .padding(.vertical, 16)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15))
    }

    private func metric(value: Int, label: String) -> some View {
        VStack(spacing: 5) {
            Text("\(value)")
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .foregroundStyle(WatchlistColor.primaryText)
            Text(label)
                .font(.system(size: 7, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(WatchlistColor.mutedText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity)
    }

    private var viewingInsights: some View {
        HStack(spacing: 10) {
            insight(
                title: "MOST ACTIVE MONTH",
                value: mostActiveMonth ?? "—",
                detail: mostActiveMonth == nil ? "No data yet" : "\(monthlyCounts.max() ?? 0) visningar"
            )
            insight(
                title: "AVERAGE / ACTIVE MONTH",
                value: String(format: "%.1f", averagePerActiveMonth),
                detail: "Filmvisningar + avsnitt"
            )
        }
    }

    private func insight(title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 8, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(WatchlistColor.mutedText)
            Text(value)
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .foregroundStyle(WatchlistColor.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(detail)
                .font(.system(size: 9))
                .foregroundStyle(WatchlistColor.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))
    }

    private var monthlySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("MONTH BY MONTH")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(WatchlistColor.secondaryText)
            VStack(spacing: 12) {
                ForEach(1...12, id: \.self) { month in
                    HStack(spacing: 10) {
                        Text(monthSymbols[month - 1].capitalized)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .frame(width: 38, alignment: .leading)
                        GeometryReader { geometry in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(WatchlistColor.accent)
                                .frame(width: monthlyCounts[month - 1] == 0 ? 0 : max(5, geometry.size.width * CGFloat(monthlyCounts[month - 1]) / CGFloat(maxMonthlyCount)), height: 7)
                                .frame(maxHeight: .infinity, alignment: .center)
                        }
                        .frame(height: 12)
                        Text(String(monthlyCounts[month - 1]))
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(WatchlistColor.primaryText)
                            .monospacedDigit()
                            .frame(width: 24, alignment: .trailing)
                    }
                }
            }
            .padding(16)
            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15))
        }
    }

    private var topSeriesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("MOST-WATCHED TV SHOWS")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(WatchlistColor.secondaryText)
            if topSeries.isEmpty {
                Text("No TV viewing sessions recorded this year.")
                    .font(.system(size: 11))
                    .foregroundStyle(WatchlistColor.mutedText)
            } else {
                VStack(spacing: 0) {
                    ForEach(topSeries) { series in
                        HStack(spacing: 12) {
                            Text(String(format: "%02d", (topSeries.firstIndex(where: { $0.id == series.id }) ?? 0) + 1))
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(WatchlistColor.accent)
                            Text(series.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(WatchlistColor.primaryText)
                                .lineLimit(1)
                            Spacer()
                            Text("\(series.count) viewings")
                                .font(.system(size: 10))
                                .foregroundStyle(WatchlistColor.secondaryText)
                        }
                        .padding(.vertical, 12)
                        if series.id != topSeries.last?.id {
                            Rectangle().fill(WatchlistColor.hairline).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15))
            }
        }
    }

    private var topMoviesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("MOST-WATCHED MOVIES")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(WatchlistColor.secondaryText)
            if topMovies.isEmpty {
                Text("No movie viewing sessions recorded this year.")
                    .font(.system(size: 11))
                    .foregroundStyle(WatchlistColor.mutedText)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(topMovies.enumerated()), id: \.element.id) { index, movie in
                        HStack(spacing: 12) {
                            Text(String(format: "%02d", index + 1))
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(WatchlistColor.accent)
                            Text(movie.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(WatchlistColor.primaryText)
                                .lineLimit(1)
                            Spacer()
                            Text("\(movie.count) times")
                                .font(.system(size: 10))
                                .foregroundStyle(WatchlistColor.secondaryText)
                        }
                        .padding(.vertical, 12)
                        if movie.id != topMovies.last?.id {
                            Rectangle().fill(WatchlistColor.hairline).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15))
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(WatchlistColor.accent)
            Text("No Statistics Yet")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText)
            Text("Log movie viewings and watched episodes to build your year in review.")
                .font(.system(size: 12))
                .foregroundStyle(WatchlistColor.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }
}
