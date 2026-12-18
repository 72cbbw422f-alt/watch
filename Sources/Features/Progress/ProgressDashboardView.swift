import SwiftUI
import SwiftData
import NukeUI
import Nuke

enum ProgressQueueOrdering {
    /// Recently watched series rise to the top when their next episode becomes
    /// available. Series without viewing history retain library recency order.
    static func shouldPrecede(
        firstWatchedAt: Date?,
        firstLibraryUpdatedAt: Date,
        secondWatchedAt: Date?,
        secondLibraryUpdatedAt: Date
    ) -> Bool {
        switch (firstWatchedAt, secondWatchedAt) {
        case let (first?, second?) where first != second:
            return first > second
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        default:
            return firstLibraryUpdatedAt > secondLibraryUpdatedAt
        }
    }
}

enum ProgressQueueRefreshSelection {
    static func isEpisodeReleased(airDate: String?, today: String) -> Bool {
        guard let airDate else { return false }
        return UpcomingDateFormatting.isOnOrBefore(airDate, today: today)
    }


    /// New series with no local episodes must be hydrated; cached series are
    /// refreshed only after the cache lifetime has elapsed.
    static func needsRefresh(
        refreshRemote: Bool,
        alreadyRefreshed: Bool,
        cachedEpisodeCount: Int,
        newestFetch: Date?,
        now: Date,
        cacheLifetime: TimeInterval
    ) -> Bool {
        guard refreshRemote, !alreadyRefreshed else { return false }
        guard cachedEpisodeCount > 0 else { return true }
        guard let newestFetch else { return true }
        return now.timeIntervalSince(newestFetch) >= cacheLifetime
    }
}

enum SeasonRefreshBatching {
    /// Splits ordered season requests into bounded groups without dropping or
    /// reordering any season. A non-positive limit safely produces no batches.
    static func batches<Element>(of elements: [Element], maximumCount: Int) -> [[Element]] {
        guard maximumCount > 0, !elements.isEmpty else { return [] }
        return stride(from: 0, to: elements.count, by: maximumCount).map { startIndex in
            Array(elements[startIndex..<min(startIndex + maximumCount, elements.count)])
        }
    }
}

struct ProgressDashboardView: View {
    @Environment(\\.modelContext) private var modelContext
    @Query(sort: \\LibraryEntry.dateUpdated, order: .reverse) private var entries: [LibraryEntry]
    @Query(filter: #Predicate<EpisodeProgress> { $0.isWatched }, sort: \\EpisodeProgress.dateUpdated, order: .reverse) private var watchedProgress: [EpisodeProgress]
    @Query(sort: [SortDescriptor(\\CachedNextEpisode.seriesID), SortDescriptor(\\CachedNextEpisode.seasonNumber), SortDescriptor(\\CachedNextEpisode.episodeNumber)]) private var cachedNextEpisodes: [CachedNextEpisode]
    @State private var nextEpisodes: [Int: TVEpisode] = [:]
    @State private var seriesEntriesSnapshot: [LibraryEntry] = []
    @State private var movieEntriesSnapshot: [LibraryEntry] = []
    @State private var isLoading = true
    @State private var episodeLoadRequestID = UUID()
    @State private var refreshedSeriesIDs: Set<Int> = []
    @State private var recentlyAdvancedSeriesIDs: [Int] = []
    @State private var selectedSegment = 0
    @State private var searchText = ""
    @State private var loadError: String?
    @AppStorage("watchlist.returnWatch.ids") private var returnWatchIDsRaw = ""

    private var seriesEntriesSeedKey: String {
        let latestLibraryUpdate = entries.first?.dateUpdated.timeIntervalSince1970 ?? 0
        let latestProgressUpdate = watchedProgress.first?.dateUpdated.timeIntervalSince1970 ?? 0
        return "\\(entries.count)#\\(latestLibraryUpdate)#\\(watchedProgress.count)#\\(latestProgressUpdate)"
    }

    private func makeSeriesEntriesSnapshot() -> [LibraryEntry] {
        entries.filter {
            MediaKind.isTelevisionStorageValue($0.mediaKind) &&
            ($0.status == .watching || $0.status == .monitoring)
        }
    }
    private func makeMovieEntriesSnapshot() -> [LibraryEntry] {
        entries.filter { $0.mediaKind == "movie" && $0.status == .wantToWatch }
    }

    private var filteredMovieEntries: [LibraryEntry] {
        guard !searchText.isEmpty else { return movieEntriesSnapshot }
        return movieEntriesSnapshot.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        let queueEntries = seriesEntriesSnapshot
        let visibleMovieEntries = filteredMovieEntries

        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 22) {
                    header
                    HStack(spacing: 8) {
                        segment("Avsnitt", value: 0)
                        segment("Filmer", value: 1)
                    }.padding(.horizontal, 20)
                    if selectedSegment == 0 { episodeQueue(entries: queueEntries) } else { movieQueue(entries: visibleMovieEntries) }
                }.padding(.top, 22).padding(.bottom, 50)
            }
            .refreshable {
                refreshedSeriesIDs.removeAll()
                await loadNextEpisodes()
            }
        }
        .searchable(text: $searchText, prompt: selectedSegment == 0 ? "Sök bland serier" : "Sök bland filmer")
        .navigationDestination(for: MediaItem.self) { MediaDetailView(item: $0) }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            WatchlistPerformanceLog.mark("progress.first_appear entries=\\(entries.count) watched=\\(watchedProgress.count) cachedEpisodes=\\(cachedNextEpisodes.count)")
        }
        .task(id: seriesEntriesSeedKey) {
            let start = ProcessInfo.processInfo.systemUptime
            let snapshot = makeSeriesEntriesSnapshot()
            guard !Task.isCancelled else { return }
            let movieSnapshot = makeMovieEntriesSnapshot()
            guard !Task.isCancelled else { return }
            seriesEntriesSnapshot = snapshot
            movieEntriesSnapshot = movieSnapshot
            // TEST A: render the queue exclusively from the local cache on entry.
            // Network hydration is deliberately reserved for pull-to-refresh.
            // This isolates whether automatic TMDB hydration is responsible for
            // the severe navigation delay reported when leaving Progress.
            await loadNextEpisodes(refreshRemote: false)
            WatchlistPerformanceLog.measure("progress.initial_local_content_ready series=\\(snapshot.count) movies=\\(movieSnapshot.count) nextEpisodes=\\(nextEpisodes.count)", since: start)
        }
    }
