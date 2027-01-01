import SwiftUI
import SwiftData
import NukeUI
import Nuke

struct HomeView: View {
    let onExplore: () -> Void
    let onCalendar: () -> Void

    @State private var selectedFilter = "All"
    @State private var selectedCollection: HomeCollection?
    @State private var trendingItems: [MediaItem] = []
    @State private var popularItems: [MediaItem] = []
    @State private var upcomingReleases: [HomeUpcomingRelease] = []
    @State private var isLoadingUpcomingReleases = false
    @State private var upcomingReleasesRequestID = UUID()
    @State private var recentlyAvailable: [HomeUpcomingRelease] = []
    @State private var isLoadingRecentlyAvailable = false
    @State private var recentlyAvailableLoadHadFailures = false
    @State private var recentlyAvailableRequestID = UUID()
    @State private var homeRecentlyAvailableProviders: [String: [TMDBWatchProvider]] = [:]
    @State private var homeRecentlyAvailableProviderFailures: Set<String> = []
    @State private var isLoadingRecentlyAvailableProviders = false
    @AppStorage("watchlist.streaming.region") private var selectedStreamingRegion = "SE"
    @State private var internationalStreaming: [HomeUpcomingRelease] = []
    @State private var internationalStreamingProviders: [String: [TMDBWatchProvider]] = [:]
    @State private var internationalProviderCatalog: [TMDBWatchProvider] = []
    @State private var isLoadingInternationalStreaming = false
    @State private var internationalStreamingError: String?
    @State private var internationalStreamingProviderLookupFailed = false
    @State private var internationalStreamingRequestID = UUID()
    @State private var selectedStreamingService: Int? = nil
    @State private var hiddenGemItems: [MediaItem] = []
    @State private var isLoadingTrending = false
    @State private var hasLoadedTrending = false
    @State private var trendingError: String?
    @State private var trendingRequestID = UUID()
    @State private var personalRecommendations: [MediaItem] = []
    @State private var isLoadingRecommendations = false
    @State private var hasLoadedRecommendations = false
    @State private var recommendationRequestID = UUID()
    @State private var continueWatchingNextEpisodes: [String: TVEpisode] = [:]
    @State private var continueWatchingRequestID = UUID()
    @AppStorage(DiscoveryCountryPreferences.storageKey) private var hiddenOriginCountries = DiscoveryCountryPreferences.defaultCodes.joined(separator: ",")
    @Query(sort: \LibraryEntry.dateUpdated, order: .reverse) private var libraryEntries: [LibraryEntry]
    @Query(filter: #Predicate<LibraryEntry> { $0.isFavorite || $0.personalRating != nil }) private var recommendationSeedEntries: [LibraryEntry]
    @Query(sort: \EpisodeProgress.dateUpdated, order: .reverse) private var episodeProgressEntries: [EpisodeProgress]
    @Environment(\.modelContext) private var modelContext
    @Query private var cachedNextEpisodeEntries: [CachedNextEpisode]
    @State private var homeLibrarySnapshot = HomeLibrarySnapshot()
    @State private var hasLoggedFirstAppearance = false
    @State private var hasLoggedFeaturedAppearance = false
    @State private var homeFirstAppearUptime: TimeInterval?

    private struct HomeLibrarySnapshot {
        var inProgress: [LibraryEntry] = []
        var followedSeries: [LibraryEntry] = []
        var savedForLater: [LibraryEntry] = []
        var savedIDs: Set<String> = []
        var entriesByStableID: [String: LibraryEntry] = [:]
    }

    private var homeLibrarySeedKey: String {
        let latestLibraryUpdate = libraryEntries.first?.dateUpdated.timeIntervalSince1970 ?? 0
        return "\(libraryEntries.count)#updated:\(latestLibraryUpdate)#\(recommendationSeedKey)"
    }

    private struct HomeShelfSnapshot {
        var tonight: [MediaItem] = []
        var mix: [MediaItem] = []
        var hiddenGems: [MediaItem] = []
    }

    @State private var homeShelfSnapshot = HomeShelfSnapshot()
    @State private var homeShelfRevision = 0

    private var homeShelfSeedKey: String {
        // Source arrays are replaced as complete responses. Increment the
        // revision at those mutation points instead of rebuilding and joining
        // every stable ID during each SwiftUI body evaluation.
        return "\(homeLibrarySeedKey)#shelves:\(homeShelfRevision)"
    }

    private func makeHomeLibrarySnapshot() -> HomeLibrarySnapshot {
        var inProgress: [LibraryEntry] = []
        var followedSeries: [LibraryEntry] = []
        var savedForLater: [LibraryEntry] = []
        var savedIDs = Set<String>()
        var entriesByStableID: [String: LibraryEntry] = [:]
        entriesByStableID.reserveCapacity(libraryEntries.count)

        // One pass over SwiftData's date-updated collection supplies all home
        // shelves and the saved-title lookup. Keep saved-for-later ordering
        // based on dateAdded.
        for entry in libraryEntries {
            // The query is newest-first; retain the newest row if an old import
            // left duplicate stable IDs behind.
            if entriesByStableID[entry.stableID] == nil {
                entriesByStableID[entry.stableID] = entry
            }
            savedIDs.insert(entry.stableID)
            if entry.status == .watching {
                inProgress.append(entry)
            }
            // Up Next is the user's "want to watch" queue. Active series
            // belong in Continue Watching; monitored series are tracked elsewhere.
            if MediaKind.isTelevisionStorageValue(entry.mediaKind) &&
                entry.status == .wantToWatch {
                followedSeries.append(entry)
            }
            if entry.status == .wantToWatch || entry.status == .monitoring {
                savedForLater.append(entry)
            }
        }
        savedForLater.sort { $0.dateAdded > $1.dateAdded }
        return HomeLibrarySnapshot(inProgress: inProgress, followedSeries: followedSeries, savedForLater: savedForLater, savedIDs: savedIDs, entriesByStableID: entriesByStableID)
    }

    private var continueWatchingSeedKey: String {
        // Library entries are already sorted by dateUpdated. A count + latest
        // update token is enough to invalidate the async task without rebuilding
        // and sorting every followed-series ID on each SwiftUI render.
        let latestLibraryUpdate = libraryEntries.first?.dateUpdated.timeIntervalSince1970 ?? 0
        let latestProgressUpdate = episodeProgressEntries.first?.dateUpdated.timeIntervalSince1970 ?? 0
        return "\(libraryEntries.count)#updated:\(latestLibraryUpdate)#progress:\(episodeProgressEntries.count)#progressUpdated:\(latestProgressUpdate)"
    }

    private var recommendationSeedKey: String {
        // Favorite and personal-rating edits both update dateUpdated in their
        // persistence actions. The library query is sorted by that field, so
        // its newest row is a constant-time invalidation token. Avoid hashing
        // every favorite/rated entry during every SwiftUI body evaluation.
        let latestLibraryUpdate = libraryEntries.first?.dateUpdated.timeIntervalSince1970 ?? 0
        return "\(libraryEntries.count)#updated:\(latestLibraryUpdate)"
    }

    private var visibleRecentlyAvailable: [HomeUpcomingRelease] {
        recentlyAvailable.filter { $0.item.isAllowedForDiscovery }
    }

    private var visibleUpcomingReleases: [HomeUpcomingRelease] {
        upcomingReleases.filter { $0.item.isAllowedForDiscovery }
    }

    private var visibleTrendingItems: [MediaItem] {
        switch selectedFilter {
        case "Movies": trendingItems.filter { $0.kind == .movie && $0.isAllowedForDiscovery }
        case "TV Shows": trendingItems.filter { $0.kind == .television && $0.isAllowedForDiscovery }
        default: trendingItems.filter(\.isAllowedForDiscovery)
        }
    }

    private let filters = ["All", "Movies", "TV Shows"]

    private func makeHomeShelves(savedIDs: Set<String>) -> (tonight: [MediaItem], mix: [MediaItem], hiddenGems: [MediaItem]) {
        let recommendationIDs = Set(personalRecommendations.map(\.stableID))
        let trendingIDs = Set(trendingItems.map(\.stableID))
        let featuredID = trendingItems.first?.stableID

        var tonightSeen = recommendationIDs
        if let featuredID { tonightSeen.insert(featuredID) }
        let tonight = trendingItems.filter { $0.isAllowedForDiscovery &&
            tonightSeen.insert($0.stableID).inserted && !savedIDs.contains($0.stableID)
        }.prefix(8).map { $0 }

        let hidden = hiddenGemItems
            .filter { $0.isAllowedForDiscovery && !savedIDs.contains($0.stableID) && !trendingIDs.contains($0.stableID) }
            .prefix(10)
            .map { $0 }

        var mixSeen = Set(tonight.map(\.stableID))
        mixSeen.formUnion(recommendationIDs)
        mixSeen.formUnion(hidden.map(\.stableID))
        if let featuredID { mixSeen.insert(featuredID) }
        let mix = trendingItems.filter {
            $0.isAllowedForDiscovery && mixSeen.insert($0.stableID).inserted && !savedIDs.contains($0.stableID)
        }.prefix(12).map { $0 }

        return (tonight, mix, hidden)
    }

    var body: some View {
        let librarySnapshot = homeLibrarySnapshot
        let entriesByStableID = librarySnapshot.entriesByStableID
        let shelves = homeShelfSnapshot
        ZStack {
            WatchlistColor.background.ignoresSafeArea()

            GeometryReader { geometry in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 30) {
                        header
                        featured
                        continueWatching(entries: librarySnapshot.inProgress)
                        homeUpNext(entries: librarySnapshot.followedSeries)
                        newToWatchSection
                        streamingCatalogButton
                        upcomingReleaseSection
                        recommendations(entriesByStableID: entriesByStableID)
                        tonightPicks(items: shelves.tonight, entriesByStableID: entriesByStableID)
                        watchlistMixSection(items: shelves.mix, entriesByStableID: entriesByStableID)
                        hiddenGemsSection(items: shelves.hiddenGems, entriesByStableID: entriesByStableID)
                        quickFilters
                        trending(entriesByStableID: entriesByStableID)
                        popularSection(entriesByStableID: entriesByStableID)
                        comingSoon(entries: librarySnapshot.savedForLater)
                    }
                    .frame(width: geometry.size.width, alignment: .leading)
                    .padding(.top, 16)
                    .padding(.bottom, 40)
                }
                .frame(width: geometry.size.width, alignment: .leading)
                .refreshable {
                    await loadTrending(force: true)
                    await loadRecentlyAvailable(force: true)
                    await loadUpcomingReleases(force: true)
                    await loadPersonalRecommendations()
                    await loadSecondaryCatalogue(force: true)
                    // Manual refresh must also bypass the 12-hour Up Next cache.
                    await loadContinueWatchingEpisodes(force: true)
                }
                .scrollClipDisabled(false)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            guard !hasLoggedFirstAppearance else { return }
            hasLoggedFirstAppearance = true
            homeFirstAppearUptime = ProcessInfo.processInfo.systemUptime
            WatchlistPerformanceLog.mark("home.first_appear")
            WatchlistPerformanceLog.mark("home.query_counts.library=\(libraryEntries.count) progress=\(episodeProgressEntries.count)")
        }
        .sheet(item: $selectedCollection) { collection in
            NavigationStack { HomeCollectionView(collection: collection) }
                .preferredColorScheme(.dark)
        }
        .task(id: homeShelfSeedKey) {
            let snapshotStart = ProcessInfo.processInfo.systemUptime
            // Build the SwiftData snapshot and discovery shelves together so a
            // library change cannot leave shelves using the previous saved-ID set.
            await Task.yield()
            let librarySnapshotStart = ProcessInfo.processInfo.systemUptime
            let snapshot = makeHomeLibrarySnapshot()
            homeLibrarySnapshot = snapshot
            WatchlistPerformanceLog.measure(
                "home.library_snapshot.complete entries=\(libraryEntries.count) saved=\(snapshot.savedIDs.count)",
                since: librarySnapshotStart
            )

            let shelvesStart = ProcessInfo.processInfo.systemUptime
            let shelves = makeHomeShelves(savedIDs: snapshot.savedIDs)
            homeShelfSnapshot = HomeShelfSnapshot(tonight: shelves.tonight, mix: shelves.mix, hiddenGems: shelves.hiddenGems)
            WatchlistPerformanceLog.measure(
                "home.shelf_derivation.complete trending=\(trendingItems.count) gems=\(hiddenGemItems.count) recommendations=\(personalRecommendations.count)",
                since: shelvesStart
            )
            WatchlistPerformanceLog.measure("home.snapshot_and_shelves.complete", since: snapshotStart)
        }
        .task {
            let catalogueStart = ProcessInfo.processInfo.systemUptime
            // Load the primary shelf first. Stagger the secondary catalogue
            // requests so they do not compete with first interaction and artwork.
            await loadTrending()
            WatchlistPerformanceLog.measure("home.trending_initial_load.complete", since: catalogueStart)
            guard !Task.isCancelled else { return }
            do {
                // Keep the first interactions responsive: stagger secondary
                // shelves instead of starting several catalogue and artwork
                // batches during the first few seconds after launch.
                try await Task.sleep(nanoseconds: 5_000_000_000)
                try Task.checkCancellation()
                // These catalogues are independent. Start them together so a
                // slow "New to watch" response cannot hold back Coming Soon.
                async let recentlyAvailableTask: Void = loadRecentlyAvailable()
                async let upcomingReleasesTask: Void = loadUpcomingReleases()
                _ = await (recentlyAvailableTask, upcomingReleasesTask)
                // Defer secondary catalogue artwork until the primary screen
                // and the first tab transitions have had time to settle.
                try await Task.sleep(nanoseconds: 10_000_000_000)
                try Task.checkCancellation()
                await loadSecondaryCatalogue()
            } catch {
                // Leaving the home screen cancels its deferred catalogue work.
            }
        }
        .task(id: recommendationSeedKey) {
            do {
                // Start recommendations after the initial interaction window,
                // but avoid leaving the section in a skeleton state for too long.
                try await Task.sleep(nanoseconds: 12_000_000_000)
                try Task.checkCancellation()
                await loadPersonalRecommendations()
            } catch {
                // Recommendations are secondary to immediate navigation.
            }
        }
        .task(id: continueWatchingSeedKey) {
            // Up Next is a secondary shelf below the hero and primary library
            // content. Let the first screen settle before starting its series-
            // by-series TMDB requests and watched-history processing.
            do {
                try await Task.sleep(nanoseconds: 30_000_000_000)
                try Task.checkCancellation()
                WatchlistPerformanceLog.mark("home.continue_watching.deferred_start")
                await loadContinueWatchingEpisodes()
            } catch {
                // A tab change or updated seed cancels work that has not started.
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image("WatchlistLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("WATCHLIST")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .tracking(2.1)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(hex: 0xF4F7FA), Color(hex: 0x9EAFBF), Color(hex: 0xE5EBF1)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                Text("MOVIES  •  TV SHOWS  •  MY LIST")
                    .font(.system(size: 7, weight: .semibold, design: .rounded))
                    .tracking(1.05)
                    .foregroundStyle(WatchlistColor.secondaryText)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Watchlist – Movies, TV Shows, My List")

            Spacer()

            Button(action: onExplore) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(WatchlistColor.primaryText)
                    .frame(width: 42, height: 42)
                    .background(.white.opacity(0.055), in: Circle())
                    .overlay(Circle().stroke(WatchlistColor.hairline, lineWidth: 1))
            }
            .accessibilityLabel("Search")

        }
        .padding(.horizontal, 20)
    }

    private var featuredItems: [MediaItem] {
        let allowedItems = trendingItems.filter(\.isAllowedForDiscovery)
        guard let first = allowedItems.first else { return [] }
        var result = [first]
        var remaining = Array(allowedItems.dropFirst())
        while result.count < 5, !remaining.isEmpty {
            let preferredKind: MediaKind = result.last?.kind == .movie ? .television : .movie
            let nextIndex = remaining.firstIndex { $0.kind == preferredKind } ?? 0
            result.append(remaining.remove(at: nextIndex))
        }
        return result
    }

    private var featured: some View {
        let items = featuredItems
        return Group {
            if !items.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(items, id: \.stableID) { item in
                            featuredCard(for: item)
                                .containerRelativeFrame(.horizontal) { width, _ in width - 40 }
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
            } else if !hasLoadedTrending {
                featuredLoadingPlaceholder
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("A HOME FOR GREAT STORIES")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.7)
                        .foregroundStyle(WatchlistColor.accent)
                    Text("Find something\nunforgettable.")
                        .font(.system(size: 35, weight: .regular, design: .serif))
                        .tracking(-0.8)
                        .foregroundStyle(WatchlistColor.primaryText)
                    Text("Discover movies and TV shows. Save your favourites and keep track of what to watch next.")
                        .font(.system(size: 13))
                        .foregroundStyle(WatchlistColor.secondaryText)
                        .lineSpacing(4)
                    Button(action: onExplore) {
                        Label("Explore your library", systemImage: "arrow.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WatchlistColor.accent)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
        }
        .onAppear {
            guard !hasLoggedFeaturedAppearance else { return }
            hasLoggedFeaturedAppearance = true
            WatchlistPerformanceLog.mark("home.featured_section_first_appearance")
            if let start = homeFirstAppearUptime {
                WatchlistPerformanceLog.measure("home.first_featured_visible", since: start)
            }
        }
    }

    private var featuredLoadingPlaceholder: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(WatchlistColor.surface)
            .overlay {
                VStack(alignment: .leading, spacing: 12) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(WatchlistColor.surfaceElevated)
                        .frame(width: 92, height: 8)
                    Spacer()
                    RoundedRectangle(cornerRadius: 5)
                        .fill(WatchlistColor.surfaceElevated)
                        .frame(width: 230, height: 27)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(WatchlistColor.surfaceElevated)
                        .frame(width: 130, height: 9)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(WatchlistColor.surfaceElevated)
                        .frame(width: 82, height: 10)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .frame(height: 286)
            .padding(.horizontal, 20)
            .accessibilityLabel("Loading featured content")
    }

    private func featuredCard(for item: MediaItem) -> some View {
        NavigationLink {
            MediaDetailView(item: item)
        } label: {
            ZStack(alignment: .bottomLeading) {
                Rectangle()
                    .fill(WatchlistColor.surfaceElevated)
                GeometryReader { proxy in
                    Group {
                        if let url = item.backdropURL {
                            LazyImage(url: url) { state in
                                if let image = state.image {
                                    image.resizable()
                                        .scaledToFill()
                                        .frame(width: proxy.size.width, height: proxy.size.height)
                                        .clipped()
                                } else if state.error != nil {
                                    artworkLoadFailurePlaceholder
                                } else {
                                    heroFallback
                                }
                            }
                            .processors([ImageProcessors.Resize(size: CGSize(width: 1170, height: 660), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
                        } else {
                            heroFallback
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                }
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.02), location: 0),
                        .init(color: .black.opacity(0.18), location: 0.38),
                        .init(color: .black.opacity(0.88), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 9) {
                    Text("PICKED FOR YOU")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.8)
                        .foregroundStyle(WatchlistColor.accent)
                    Text(item.title)
                        .font(.system(size: 27, weight: .semibold, design: .serif))
                        .tracking(-0.5)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    HStack(spacing: 10) {
                        Text(item.kind.displayName.uppercased())
                        if let year = item.releaseDate?.prefix(4), !year.isEmpty {
                            Text("·")
                            Text(String(year))
                        }
                        if item.voteAverage > 0 {
                            Label(String(format: "%.1f", item.voteAverage), systemImage: "star.fill")
                        }
                    }
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.82))
                    Label("View title", systemImage: "arrow.up.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WatchlistColor.accent)
                        .padding(.top, 2)
                }
                .padding(20)
            }
            .frame(height: 286)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(WatchlistColor.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var artworkLoadFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 16, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }

    private var heroFallback: some View {
        LinearGradient(
            colors: [WatchlistColor.surfaceElevated, WatchlistColor.backgroundElevated],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var quickFilters: some View {
        HStack(spacing: 9) {
            ForEach(filters, id: \.self) { filter in
                Button {
                    withAnimation(.snappy(duration: 0.22)) { selectedFilter = filter }
                } label: {
                    Text(filter)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(selectedFilter == filter ? WatchlistColor.primaryText : WatchlistColor.secondaryText)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background {
                            Capsule().fill(selectedFilter == filter ? WatchlistColor.surfaceElevated : WatchlistColor.surface)
                        }
                        .overlay(Capsule().stroke(selectedFilter == filter ? WatchlistColor.accent.opacity(0.45) : WatchlistColor.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
    }

    private func homeUpNext(entries followedSeries: [LibraryEntry]) -> some View {
        let entries = followedSeries.filter {
            continueWatchingNextEpisodes[$0.stableID] != nil
        }

        return Group {
            if !entries.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    sectionHeading(
                        "Up Next",
                        eyebrow: "NEXT EPISODES IN YOUR SHOWS",
                        trailing: "\(entries.count) TV SHOWS"
                    )
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 12) {
                            ForEach(entries.prefix(10)) { entry in
                                NavigationLink { MediaDetailView(item: entry.mediaItem) } label: {
                                    UpNextEpisodeCard(
                                        entry: entry,
                                        episode: continueWatchingNextEpisodes[entry.stableID]
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                }
            }
        }
    }

    @MainActor
    private func loadContinueWatchingEpisodes(force: Bool = false) async {
        let continueWatchingStart = ProcessInfo.processInfo.systemUptime
        // This async task only needs the monitored series. Building the full
        // home snapshot here also allocated the saved-ID set, stable-ID lookup
        // and sorted saved-for-later shelf a second time for no benefit.
        // libraryEntries is already ordered newest-first by its SwiftData query.
        let seriesFilterStart = ProcessInfo.processInfo.systemUptime
        let series = libraryEntries.filter {
            MediaKind.isTelevisionStorageValue($0.mediaKind) &&
                $0.status == .wantToWatch
        }
        WatchlistPerformanceLog.measure(
            "home.continue_watching.series_filter_complete libraryEntries=\(libraryEntries.count) series=\(series.count)",
            since: seriesFilterStart
        )
        let requestID = UUID()
        continueWatchingRequestID = requestID
        guard !series.isEmpty else {
            continueWatchingNextEpisodes = [:]
            return
        }

        let seedBuildStart = ProcessInfo.processInfo.systemUptime
        // Up Next renders at most ten cards. Do not hydrate every followed
        // series in a large library when only the first ten can be displayed.
        // Existing valid cache entries for the full library remain available;
        // remote refresh is limited to the visible shelf's candidates.
        let visibleSeries = Array(series.prefix(10))
        let seeds = visibleSeries.map { (stableID: $0.stableID, tmdbID: $0.tmdbID) }
        WatchlistPerformanceLog.measure(
            "home.continue_watching.seeds_built visible=\(seeds.count) librarySeries=\(series.count)",
            since: seedBuildStart
        )
        // Use the exact stable ID format consumed by TVEpisodeSelection.
        // A delimiter-based key here previously never matched "tv-{id}-s{n}-e{n}",
        // causing Up Next to repeatedly suggest S01:E01 even when it was watched.
        // The SwiftData query already restricts this collection to watched episodes.
        let watchedKeyBuildStart = ProcessInfo.processInfo.systemUptime
        let watchedKeys = Set(episodeProgressEntries.lazy.filter(\.isWatched).map(\.stableID))
        let todayISODate = UpcomingDateFormatting.todayISODate()
        let cacheLifetime: TimeInterval = 12 * 60 * 60
        let now = Date.now
        // Render a valid persisted Up Next item immediately. A fresh candidate
        // is already good enough for this visit; do not refetch every followed
        // series whenever Home appears. Missing, watched, invalid or expired
        // candidates still go through TMDB so the shelf can recover promptly.
        let seriesByTMDBID = Dictionary(series.map { ($0.tmdbID, $0.stableID) }, uniquingKeysWith: { first, _ in first })
        var newestCachedRows: [Int: CachedNextEpisode] = [:]
        for cached in cachedNextEpisodeEntries {
            guard seriesByTMDBID[cached.seriesID] != nil,
                  cached.seasonNumber > 0,
                  cached.episodeNumber > 0,
                  cached.airDate.map({ UpcomingDateFormatting.isOnOrBefore($0, today: todayISODate) }) == true,
                  !watchedKeys.contains(cached.stableID) else { continue }
            if let current = newestCachedRows[cached.seriesID] {
                // Fetch timestamps can be identical for legacy rows written in
                // the same transaction. Break ties by episode order so SwiftData
                // query ordering never decides which stale candidate is shown.
                let shouldKeepCurrent: Bool
                if current.fetchedAt != cached.fetchedAt {
                    shouldKeepCurrent = current.fetchedAt > cached.fetchedAt
                } else if current.seasonNumber != cached.seasonNumber {
                    shouldKeepCurrent = current.seasonNumber < cached.seasonNumber
                } else if current.episodeNumber != cached.episodeNumber {
                    shouldKeepCurrent = current.episodeNumber < cached.episodeNumber
                } else {
                    shouldKeepCurrent = current.stableID <= cached.stableID
                }
                if shouldKeepCurrent { continue }
            }
            newestCachedRows[cached.seriesID] = cached
        }
        var cachedResults: [String: TVEpisode] = [:]
        var freshCachedSeriesIDs = Set<Int>()
        for (seriesID, cached) in newestCachedRows {
            guard let stableID = seriesByTMDBID[seriesID] else { continue }
            cachedResults[stableID] = cached.episode
            if now.timeIntervalSince(cached.fetchedAt) < cacheLifetime {
                freshCachedSeriesIDs.insert(seriesID)
            }
        }
        let refreshSeeds = seeds.filter { force || !freshCachedSeriesIDs.contains($0.tmdbID) }
        WatchlistPerformanceLog.mark(
            "home.continue_watching.cache_status fresh=\(freshCachedSeriesIDs.count) refresh=\(refreshSeeds.count) cachedCandidates=\(cachedResults.count)"
        )
        continueWatchingNextEpisodes = cachedResults
        WatchlistPerformanceLog.mark(cachedResults.isEmpty
            ? "home.continue_watching.cache_miss"
            : "home.continue_watching.cache_hit count=\(cachedResults.count)")
        WatchlistPerformanceLog.measure("home.continue_watching.watched_keys_built count=\(watchedKeys.count) series=\(series.count)", since: watchedKeyBuildStart)
        guard TMDBConfiguration.isConfigured else {
            // Local cache remains useful offline or before credentials are configured.
            continueWatchingNextEpisodes = cachedResults
            WatchlistPerformanceLog.mark("home.continue_watching.cache_only_no_tmdb_configuration count=\(cachedResults.count)")
            return
        }
        let client = TMDBConfiguration.makeClient()
        guard !refreshSeeds.isEmpty else {
            WatchlistPerformanceLog.mark("home.continue_watching.cache_fresh_all series=\(seeds.count)")
            return
        }
        var results: [String: TVEpisode] = [:]
        let maximumConcurrentSeries = 3
        let remoteFetchStart = ProcessInfo.processInfo.systemUptime
        var detailsRequestSeconds = 0.0
        var seasonRequestSeconds = 0.0
        var seasonRequestCount = 0
        var slowestSeriesSeconds = 0.0
        var failureCounts: [String: Int] = [:]
        var successfullyFetchedSeries = Set<String>()

        // Limit simultaneous TMDB work. Large imports can contain many followed
        // series, and starting every season request at once competes with UI work.
        // Return per-series timings so the aggregate log separates series-detail
        // latency from season-detail latency without emitting dozens of log lines.
        await withTaskGroup(of: (String, TVEpisode?, Double, Double, Int, Double, String?).self) { group in
            var nextSeedIndex = 0

            func addNextSeriesTask() {
                guard nextSeedIndex < refreshSeeds.count else { return }
                let seed = refreshSeeds[nextSeedIndex]
                nextSeedIndex += 1

                group.addTask {
                    let seriesStart = ProcessInfo.processInfo.systemUptime
                    var detailsSeconds = 0.0
                    var seasonsSeconds = 0.0
                    var requestedSeasons = 0
                    do {
                        let detailsStart = ProcessInfo.processInfo.systemUptime
                        let details = try await client.televisionDetails(id: seed.tmdbID)
                        detailsSeconds = ProcessInfo.processInfo.systemUptime - detailsStart
                        let seasons = details.regularSeasons.sorted {
                            $0.seasonNumber < $1.seasonNumber
                        }

                        // The next unwatched episode is normally in the earliest
                        // incomplete season. Stop there instead of downloading every
                        // season of a long-running series.
                        for season in seasons {
                            try Task.checkCancellation()
                            let seasonStart = ProcessInfo.processInfo.systemUptime
                            let seasonDetails = try await client.televisionSeason(
                                id: seed.tmdbID,
                                seasonNumber: season.seasonNumber
                            )
                            seasonsSeconds += ProcessInfo.processInfo.systemUptime - seasonStart
                            requestedSeasons += 1
                            if let next = TVEpisodeSelection.nextUnwatchedEpisode(
                                in: seasonDetails.episodes,
                                seriesID: seed.tmdbID,
                                watchedKeys: watchedKeys,
                                todayISODate: todayISODate
                            ) {
                                return (seed.stableID, next, detailsSeconds, seasonsSeconds, requestedSeasons, ProcessInfo.processInfo.systemUptime - seriesStart, nil)
                            }
                        }
                        return (seed.stableID, nil, detailsSeconds, seasonsSeconds, requestedSeasons, ProcessInfo.processInfo.systemUptime - seriesStart, nil)
                    } catch {
                        // A replaced home task is expected; do not count cancellation as a request failure.
                        if Task.isCancelled || error is CancellationError {
                            return (seed.stableID, nil, detailsSeconds, seasonsSeconds, requestedSeasons, ProcessInfo.processInfo.systemUptime - seriesStart, nil)
                        }
                        let failureKind: String
                        if let tmdbError = error as? TMDBError {
                            switch tmdbError {
                            case .missingAccessToken: failureKind = "missing_access_token"
                            case .invalidResponse: failureKind = "invalid_response"
                            case .httpStatus(let status): failureKind = "http_\(status)"
                            case .decodingFailed: failureKind = "decoding_failed"
                            }
                        } else if let urlError = error as? URLError {
                            failureKind = "url_\(urlError.code.rawValue)"
                        } else {
                            failureKind = String(describing: type(of: error))
                        }
                        return (seed.stableID, nil, detailsSeconds, seasonsSeconds, requestedSeasons, ProcessInfo.processInfo.systemUptime - seriesStart, failureKind)
                    }
                }
            }

            for _ in 0..<min(maximumConcurrentSeries, refreshSeeds.count) {
                addNextSeriesTask()
            }

            while let (stableID, episode, detailsSeconds, seasonsSeconds, requestedSeasons, seriesSeconds, failureKind) = await group.next() {
                guard !Task.isCancelled, continueWatchingRequestID == requestID else {
                    group.cancelAll()
                    return
                }
                if let episode { results[stableID] = episode }
                if failureKind == nil { successfullyFetchedSeries.insert(stableID) }
                detailsRequestSeconds += detailsSeconds
                seasonRequestSeconds += seasonsSeconds
                seasonRequestCount += requestedSeasons
                slowestSeriesSeconds = max(slowestSeriesSeconds, seriesSeconds)
                if let failureKind { failureCounts[failureKind, default: 0] += 1 }
                addNextSeriesTask()
            }
        }

        WatchlistPerformanceLog.measure(
            "home.continue_watching.remote_fetch_complete requestedSeries=\(refreshSeeds.count) resolved=\(results.count) failures=\(failureCounts.values.reduce(0, +)) failureKinds=\(failureCounts.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ",")) concurrency=\(maximumConcurrentSeries) detailsTotal=\(String(format: "%.3f", detailsRequestSeconds))s seasonTotal=\(String(format: "%.3f", seasonRequestSeconds))s seasonRequests=\(seasonRequestCount) slowestSeries=\(String(format: "%.3f", slowestSeriesSeconds))s",
            since: remoteFetchStart
        )
        guard !Task.isCancelled, continueWatchingRequestID == requestID else { return }

        // Keep a valid persisted candidate visible when its refresh failed.
        // A successful refresh replaces the cache entry, or removes it when
        // there is no longer an aired unwatched episode.
        var mergedResults = cachedResults
        for stableID in successfullyFetchedSeries {
            mergedResults.removeValue(forKey: stableID)
        }
        mergedResults.merge(results) { _, refreshed in refreshed }
        continueWatchingNextEpisodes = mergedResults
        persistContinueWatchingCache(results, series: series, successfullyFetchedSeries: successfullyFetchedSeries)
        WatchlistPerformanceLog.measure("home.continue_watching.complete resolved=\(results.count) series=\(series.count)", since: continueWatchingStart)
    }

    @MainActor
    private func persistContinueWatchingCache(
        _ results: [String: TVEpisode],
        series: [LibraryEntry],
        successfullyFetchedSeries: Set<String>
    ) {
        let seriesByStableID = Dictionary(uniqueKeysWithValues: series.map { ($0.stableID, $0.tmdbID) })
        do {
            for stableID in successfullyFetchedSeries {
                guard let seriesID = seriesByStableID[stableID] else { continue }
                let existingRows = cachedNextEpisodeEntries.filter { $0.seriesID == seriesID }
                guard let episode = results[stableID] else {
                    // A successful refresh with no unwatched aired episode must
                    // clear the previous candidate; a failed request must not.
                    for stale in existingRows { modelContext.delete(stale) }
                    continue
                }
                let episodeStableID = EpisodeProgress.makeStableID(
                    seriesID: seriesID,
                    seasonNumber: episode.seasonNumber,
                    episodeNumber: episode.episodeNumber
                )
                if let cached = existingRows.first(where: { $0.stableID == episodeStableID }) {
                    cached.update(with: episode)
                } else {
                    modelContext.insert(CachedNextEpisode(seriesID: seriesID, episode: episode))
                }
                // Keep exactly one current candidate per series. Otherwise a stale
                // episode can be selected after a later refresh or watched-state change.
                for stale in existingRows where stale.stableID != episodeStableID {
                    modelContext.delete(stale)
                }
            }
            try modelContext.save()
            WatchlistPerformanceLog.mark("home.continue_watching.cache_saved count=\(results.count)")
        } catch {
            modelContext.rollback()
            WatchlistPerformanceLog.mark("home.continue_watching.cache_save_failed")
        }
    }

    private func continueWatching(entries: [LibraryEntry]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeading("Continue Watching", eyebrow: "YOUR JOURNEY", trailing: "\(entries.count) IN PROGRESS")
            if entries.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "play.circle")
                        .font(.system(size: 21, weight: .light))
                        .foregroundStyle(WatchlistColor.accent)
                        .frame(width: 44, height: 44)
                        .background(WatchlistColor.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your watchlist is ready")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Mark a title as currently watching in your library and it will appear here.")
                            .font(.system(size: 10))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(WatchlistColor.hairline, lineWidth: 1))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(entries.prefix(8)) { entry in
                            NavigationLink { MediaDetailView(item: entry.mediaItem) } label: {
                                ContinueWatchingCard(entry: entry)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
        .padding(.horizontal, 20)
    }

    private func tonightPicks(items: [MediaItem], entriesByStableID: [String: LibraryEntry]) -> some View {
        posterCarousel(
            title: "What to Watch Tonight",
            eyebrow: "SOMETHING TO WATCH",
            trailing: "For You",
            items: items,
            entriesByStableID: entriesByStableID
        )
    }

    private func watchlistMixSection(items: [MediaItem], entriesByStableID: [String: LibraryEntry]) -> some View {
        posterCarousel(
            title: "Watchlist Mix",
            eyebrow: "DIN PERSONLIGA MIX",
            trailing: "Blandat",
            items: items,
            entriesByStableID: entriesByStableID
        )
    }

    private func hiddenGemsSection(items: [MediaItem], entriesByStableID: [String: LibraryEntry]) -> some View {
        posterCarousel(
            title: "Hidden Gems",
            eyebrow: "HIGHLY RATED · WORTH DISCOVERING",
            trailing: "Discover",
            items: items,
            collection: .hiddenGems,
            entriesByStableID: entriesByStableID
        )
    }

    @ViewBuilder
    private func posterCarousel(title: String, eyebrow: String, trailing: String, items: [MediaItem], collection: HomeCollection? = nil, entriesByStableID: [String: LibraryEntry]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .bottom, spacing: 8) {
                    sectionHeading(title, eyebrow: eyebrow, trailing: trailing)
                    if let collection {
                        Button("See all") { selectedCollection = collection }
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(WatchlistColor.accent)
                            .padding(.trailing, 20)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 13) {
                        ForEach(Array(items.enumerated()), id: \.element.stableID) { index, item in
                            NavigationLink { MediaDetailView(item: item) } label: {
                                MediaPosterTile(item: item, rank: index + 1, savedEntry: entriesByStableID[item.stableID])
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    private func recommendations(entriesByStableID: [String: LibraryEntry]) -> some View {
        let visibleRecommendations = personalRecommendations.filter(\.isAllowedForDiscovery)
        let hasRecommendationSeeds = TMDBConfiguration.isConfigured &&
            recommendationSeedEntries.contains { $0.isFavorite || ($0.personalRating ?? 0) >= 8 }

        return Group {
            if hasRecommendationSeeds || !visibleRecommendations.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    sectionHeading("Picked for You", eyebrow: "BASED ON YOUR LIBRARY", trailing: "Personalised")
                    if personalRecommendations.isEmpty && (!hasLoadedRecommendations || isLoadingRecommendations) {
                        recommendationLoadingPlaceholder
                    } else if visibleRecommendations.isEmpty {
                        Text("No new recommendations right now.")
                            .font(.system(size: 11))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 13) {
                                ForEach(Array(visibleRecommendations.enumerated()), id: \.element.stableID) { index, item in
                                    NavigationLink { MediaDetailView(item: item) } label: {
                                        MediaPosterTile(item: item, rank: index + 1, savedEntry: entriesByStableID[item.stableID])
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                    }
                }
            }
        }
    }

    private var recommendationLoadingPlaceholder: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 13) {
                ForEach(0..<3, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(WatchlistColor.surfaceElevated)
                            .frame(width: 132, height: 184)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(WatchlistColor.surfaceElevated)
                            .frame(width: 104, height: 9)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(WatchlistColor.surfaceElevated)
                            .frame(width: 70, height: 7)
                    }
                    .frame(width: 132, alignment: .leading)
                }
            }
            .padding(.horizontal, 20)
        }
        .accessibilityLabel("Loading personal recommendations")
    }

    @MainActor
    private func loadPersonalRecommendations() async {
        let requestID = UUID()
        recommendationRequestID = requestID

        guard TMDBConfiguration.isConfigured else {
            personalRecommendations = []
            homeShelfRevision &+= 1
            isLoadingRecommendations = false
            hasLoadedRecommendations = true
            return
        }

        // The dedicated SwiftData query already limits this collection to
        // favorites and titles with a personal rating. Avoid rescanning the
        // full library when recommendations are refreshed.
        let seeds = recommendationSeedEntries
            .filter { $0.isFavorite || ($0.personalRating ?? 0) >= 8 }
            .sorted {
                let firstScore = ($0.isFavorite ? 100 : 0) + ($0.personalRating ?? 0)
                let secondScore = ($1.isFavorite ? 100 : 0) + ($1.personalRating ?? 0)
                if firstScore != secondScore { return firstScore > secondScore }
                return $0.dateUpdated > $1.dateUpdated
            }
            .prefix(3)

        guard !seeds.isEmpty else {
            personalRecommendations = []
            homeShelfRevision &+= 1
            isLoadingRecommendations = false
            hasLoadedRecommendations = true
            return
        }

        isLoadingRecommendations = true
        defer {
            if recommendationRequestID == requestID {
                isLoadingRecommendations = false
                hasLoadedRecommendations = true
            }
        }

        let client = TMDBConfiguration.makeClient()
        let savedIDs = Set(libraryEntries.map(\.stableID))
        // Snapshot SwiftData-backed values before crossing task boundaries.
        let seedItems = seeds.map { $0.mediaItem }
        var seedResults = Array(repeating: [MediaItem](), count: seedItems.count)

        // Interleave results as each favorite responds. A slow request must
        // not hold back recommendations already returned by the other seeds.
        func mergedRecommendations() -> [MediaItem] {
            var recommendations: [MediaItem] = []
            var recommendedIDs = Set<String>()
            let longestResult = seedResults.map(\.count).max() ?? 0
            for index in 0..<longestResult {
                for results in seedResults where index < results.count {
                    let item = results[index]
                    guard item.isAllowedForDiscovery,
                          recommendedIDs.insert(item.stableID).inserted else { continue }
                    recommendations.append(item)
                    if recommendations.count == 12 { break }
                }
                if recommendations.count == 12 { break }
            }
            return recommendations
        }

        await withTaskGroup(of: (Int, [MediaItem]).self) { group in
            for (index, seedItem) in seedItems.enumerated() {
                group.addTask {
                    let results = (try? await client.similarTitles(to: seedItem)) ?? []
                    let filtered = results.filter {
                        $0.isAllowedForDiscovery && !savedIDs.contains($0.stableID) && $0.id > 0
                    }
                    return (index, filtered)
                }
            }

            for await (index, results) in group {
                guard !Task.isCancelled, recommendationRequestID == requestID else {
                    group.cancelAll()
                    return
                }
                seedResults[index] = results
                let partialRecommendations = mergedRecommendations()
                if !partialRecommendations.isEmpty {
                    personalRecommendations = partialRecommendations
                    homeShelfRevision &+= 1
                    WatchlistPerformanceLog.mark(
                        "home.recommendations.partial_ready seeds=\(seedResults.filter { !$0.isEmpty }.count)/\(seedItems.count) items=\(partialRecommendations.count)"
                    )
                }
            }
        }

        guard !Task.isCancelled, recommendationRequestID == requestID else { return }
        personalRecommendations = mergedRecommendations()
        homeShelfRevision &+= 1
    }

    private func trending(entriesByStableID: [String: LibraryEntry]) -> some View {
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                sectionHeading("Trending", eyebrow: "TRENDING GLOBALLY", trailing: "This Week")
                Button("See all") { selectedCollection = .trending }
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(WatchlistColor.accent)
                    .padding(.trailing, 20)
            }
            if isLoadingTrending && trendingItems.isEmpty {
                ProgressView()
                    .tint(WatchlistColor.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
            } else if let trendingError, trendingItems.isEmpty {
                Text(trendingError)
                    .font(.system(size: 11))
                    .foregroundStyle(WatchlistColor.secondaryText)
                    .padding(.horizontal, 20)
            } else if trendingItems.isEmpty {
                Text(TMDBConfiguration.isConfigured
                     ? "Nothing to show right now. Please try again in a moment."
                     : "Add your TMDB token to see this week’s most popular movies and TV shows.")
                    .font(.system(size: 11))
                    .foregroundStyle(WatchlistColor.secondaryText)
                    .padding(.horizontal, 20)
            } else {
                let discoveryItems = visibleTrendingItems.filter { $0.stableID != trendingItems.first?.stableID }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 13) {
                        ForEach(Array(discoveryItems.prefix(12).enumerated()), id: \.element.stableID) { index, item in
                            NavigationLink { MediaDetailView(item: item) } label: {
                                MediaPosterTile(item: item, rank: index + 2, savedEntry: entriesByStableID[item.stableID])
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    private func popularSection(entriesByStableID: [String: LibraryEntry]) -> some View {
        posterCarousel(
            title: "Popular",
            eyebrow: "POPULAR MOVIES & TV SHOWS",
            trailing: "Most Popular",
            items: popularItems,
            collection: .popular,
            entriesByStableID: entriesByStableID
        )
    }

    @MainActor
    private func loadTrending(force: Bool = false) async {
        guard force || (!isLoadingTrending && !hasLoadedTrending) else { return }
        guard TMDBConfiguration.isConfigured else {
            hasLoadedTrending = true
            return
        }

        let requestID = UUID()
        trendingRequestID = requestID
        isLoadingTrending = true
        trendingError = nil
        defer {
            if trendingRequestID == requestID {
                isLoadingTrending = false
                hasLoadedTrending = true
            }
        }

        let client = TMDBConfiguration.makeClient()

        // Prioritize the featured shelf: it is the first visual element on the
        // home screen. Do not start the secondary discovery requests until its
        // data has arrived, so the initial render competes with less network and
        // decoding work.
        do {
            let requestStart = ProcessInfo.processInfo.systemUptime
            let results = try await TMDBTrendingCache.shared.load(using: client, forceRefresh: force)
            WatchlistPerformanceLog.measure("home.trending.request_complete results=\(results.count)", since: requestStart)
            guard !Task.isCancelled, trendingRequestID == requestID else { return }
            trendingItems = results.filter(\.isAllowedForDiscovery)
            homeShelfRevision &+= 1
        } catch {
            guard !Task.isCancelled, trendingRequestID == requestID else { return }
            trendingError = error.localizedDescription
        }

    }

    @MainActor
    private func loadSecondaryCatalogue(force: Bool = false) async {
        guard TMDBConfiguration.isConfigured else { return }
        let client = TMDBConfiguration.makeClient()

        // These shelves are far below the initial viewport. Fetch them only
        // after the primary catalogue and first-screen content have settled.
        async let gems = client.hiddenGems()
        async let popular = client.popularTitles()

        do {
            let started = ProcessInfo.processInfo.systemUptime
            let results = try await gems
            WatchlistPerformanceLog.measure("home.hidden_gems.request_complete results=\(results.count)", since: started)
            guard !Task.isCancelled else { return }
            hiddenGemItems = results.filter(\.isAllowedForDiscovery)
            homeShelfRevision &+= 1
        } catch {
            guard !Task.isCancelled else { return }
            if force { hiddenGemItems = [] }
            homeShelfRevision &+= 1
        }

        do {
            let started = ProcessInfo.processInfo.systemUptime
            let results = try await popular
            WatchlistPerformanceLog.measure("home.popular.request_complete results=\(results.count)", since: started)
            guard !Task.isCancelled else { return }
            popularItems = results.filter(\.isAllowedForDiscovery)
        } catch {
            guard !Task.isCancelled else { return }
            if force { popularItems = [] }
        }
    }

    private var newToWatchSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("NEW IN YOUR REGION")
                        .font(.system(size: 8, weight: .heavy))
                        .tracking(1.6)
                        .foregroundStyle(WatchlistColor.accent)
                    Text("New to watch")
                        .font(.system(size: 21, weight: .semibold, design: .serif))
                        .foregroundStyle(WatchlistColor.primaryText)
                }
                Spacer()
                Text("LAST 45 DAYS")
                    .font(.system(size: 8, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(WatchlistColor.mutedText)
            }
            .padding(.horizontal, 20)

            if isLoadingRecentlyAvailable && recentlyAvailable.isEmpty {
                ProgressView().tint(WatchlistColor.accent).padding(.horizontal, 20)
            } else if visibleRecentlyAvailable.isEmpty {
                Text(recentlyAvailableLoadHadFailures
                     ? "New releases could not be loaded right now. Pull to refresh and try again."
                     : "New theatrical and streaming releases appear here when available in your region.")
                    .font(.system(size: 11))
                    .foregroundStyle(WatchlistColor.secondaryText)
                    .padding(.horizontal, 20)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 13) {
                        ForEach(Array(visibleRecentlyAvailable.prefix(16).enumerated()), id: \.element.id) { index, release in
                            NavigationLink { MediaDetailView(item: release.item) } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    ZStack(alignment: .topLeading) {
                                        MediaPosterTile(item: release.item, rank: nil, savedEntry: nil)
                                        Text(release.kindLabel.uppercased())
                                            .font(.system(size: 7, weight: .heavy))
                                            .tracking(0.65)
                                            .foregroundStyle(Color.white)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 5)
                                            .background(WatchlistColor.accent.opacity(0.95), in: Capsule())
                                            .padding(7)
                                    }
                                    .frame(width: 132)
                                    Text(release.dateLabel)
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(WatchlistColor.accent)
                                        .lineLimit(1)
                                    let providers = (homeRecentlyAvailableProviders[release.id] ?? [])
                                        .filter { HomeStreamingService.match($0.providerName) != nil }
                                        .sorted {
                                            (HomeStreamingService.match($0.providerName)?.rawValue ?? Int.max) <
                                            (HomeStreamingService.match($1.providerName)?.rawValue ?? Int.max)
                                        }
                                    if !providers.isEmpty {
                                        HStack(spacing: 5) {
                                            ForEach(providers.prefix(3)) { provider in
                                                if let url = provider.logoURL {
                                                    LazyImage(url: url) { state in
                                                        if let image = state.image {
                                                            image.resizable().scaledToFit()
                                                        } else {
                                                            Text(provider.providerName)
                                                                .font(.system(size: 7, weight: .medium))
                                                                .foregroundStyle(WatchlistColor.secondaryText)
                                                        }
                                                    }
                                                    // Provider marks render at 21×21 points; cap decoding at 3×.
                                                    .processors([ImageProcessors.Resize(size: CGSize(width: 63, height: 63), contentMode: .aspectFit)])
                                                    .frame(width: 21, height: 21)
                                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(WatchlistColor.hairline, lineWidth: 1))
                                                    .accessibilityLabel(provider.providerName)
                                                }
                                            }
                                        }
                                    } else if homeRecentlyAvailableProviderFailures.contains(release.id) {
                                        Text("Availability temporarily unavailable")
                                            .font(.system(size: 8, weight: .medium))
                                            .foregroundStyle(WatchlistColor.mutedText)
                                            .lineLimit(1)
                                    } else if isLoadingRecentlyAvailableProviders && homeRecentlyAvailableProviders[release.id] == nil {
                                        Text("Loading providers…")
                                            .font(.system(size: 8, weight: .medium))
                                            .foregroundStyle(WatchlistColor.mutedText)
                                            .lineLimit(1)
                                    } else {
                                        Text("Availability not listed")
                                            .font(.system(size: 8, weight: .medium))
                                            .foregroundStyle(WatchlistColor.mutedText)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(width: 132, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    private let streamingRegions: [(code: String, label: String)] = [
        ("SE", "Sweden"), ("NO", "Norway"), ("DK", "Denmark"),
        ("FI", "Finland"), ("GB", "United Kingdom"), ("US", "United States"),
        ("DE", "Germany"), ("FR", "France"), ("ES", "Spain"),
        ("IT", "Italy"), ("NL", "Netherlands"), ("BE", "Belgium"),
        ("AT", "Austria"), ("PL", "Poland"), ("PT", "Portugal"),
        ("CH", "Switzerland"), ("IE", "Ireland")
    ]

    // Cache the provider grouping instead of rebuilding and sorting it every
    // time SwiftUI reevaluates the home screen while streaming data is arriving.
    @State private var cachedStreamingProviderShelves: [HomeStreamingProviderShelf] = []
    @State private var cachedAllStreamingReleases: [HomeUpcomingRelease] = []

    private var streamingProviderShelves: [HomeStreamingProviderShelf] {
        cachedStreamingProviderShelves
    }

    private var visibleStreamingShelves: [HomeStreamingProviderShelf] {
        guard let selectedStreamingService else { return cachedStreamingProviderShelves }
        return cachedStreamingProviderShelves.filter { $0.service.rawValue == selectedStreamingService }
    }

    private var allStreamingReleases: [HomeUpcomingRelease] {
        cachedAllStreamingReleases
    }

    private func rebuildStreamingPresentation(releases: [HomeUpcomingRelease], providers: [String: [TMDBWatchProvider]]) {
        var grouped: [HomeStreamingService: HomeStreamingProviderShelf] = [:]
        var seenReleaseIDsByService: [HomeStreamingService: Set<String>] = [:]
        for release in releases {
            for provider in providers[release.id] ?? [] {
                guard let service = HomeStreamingService.match(provider.providerName) else { continue }
                if grouped[service] == nil {
                    grouped[service] = HomeStreamingProviderShelf(
                        provider: provider,
                        service: service,
                        releases: []
                    )
                }
                // TMDB may return multiple provider aliases for the same service
                // (for example Max/HBO Max). Keep one card per title in each shelf.
                guard seenReleaseIDsByService[service, default: []].insert(release.id).inserted else {
                    continue
                }
                grouped[service]?.releases.append(release)
            }
        }
        let shelves = grouped.values
            .map { shelf in
                HomeStreamingProviderShelf(
                    provider: shelf.provider,
                    service: shelf.service,
                    releases: shelf.releases.sorted { $0.sortDate > $1.sortDate }
                )
            }
            .filter { !$0.releases.isEmpty }
            .sorted { $0.service.rawValue < $1.service.rawValue }
        cachedStreamingProviderShelves = shelves

        var seen = Set<String>()
        cachedAllStreamingReleases = shelves
            .flatMap(\.releases)
            .sorted { $0.sortDate > $1.sortDate }
            .filter { seen.insert($0.id).inserted }
            .map { $0 }
    }

    private var streamingCatalogButton: some View {
        NavigationLink {
            StreamingCatalogPage(
                content: AnyView(internationalStreamingSection(isFullPage: true)),
                region: $selectedStreamingRegion,
                load: { region in await loadInternationalStreaming(region: region) },
                refresh: { await loadInternationalStreaming(region: selectedStreamingRegion) }
            )
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.rectangle.on.rectangle")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(WatchlistColor.accent)
                    .frame(width: 42, height: 42)
                    .background(WatchlistColor.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Streaming")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(WatchlistColor.primaryText)
                    Text("The latest movies and TV shows")
                        .font(.system(size: 10))
                        .foregroundStyle(WatchlistColor.secondaryText)
                }
                Spacer()
                Image(systemName: "arrow.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(WatchlistColor.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(WatchlistColor.hairline, lineWidth: 1))
            .padding(.horizontal, 20)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open Streaming")
    }

    private func internationalStreamingSection(isFullPage: Bool) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 5) {
                Text("STREAMING")
                    .font(.system(size: 8, weight: .heavy))
                    .tracking(1.6)
                    .foregroundStyle(WatchlistColor.accent)
                HStack {
                    Text("New on streaming")
                        .font(.system(size: 21, weight: .semibold, design: .serif))
                        .foregroundStyle(WatchlistColor.primaryText)
                    Spacer()
                    if isFullPage {
                        Text(selectedStreamingRegion)
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(WatchlistColor.accent)
                            .padding(.horizontal, 9).padding(.vertical, 6)
                            .background(WatchlistColor.accent.opacity(0.12), in: Capsule())
                    } else {
                        NavigationLink {
                            StreamingCatalogPage(
                                content: AnyView(internationalStreamingSection(isFullPage: true)),
                                region: $selectedStreamingRegion,
                                load: { region in await loadInternationalStreaming(region: region) },
                                refresh: { await loadInternationalStreaming(region: selectedStreamingRegion) }
                            )
                        } label: {
                            HStack(spacing: 5) {
                                Text("See all")
                                Image(systemName: "arrow.right")
                            }
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(WatchlistColor.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("Choose a provider to see its latest movies and TV shows.")
                    .font(.system(size: 10))
                    .foregroundStyle(WatchlistColor.secondaryText)
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(streamingRegions, id: \.code) { region in
                        Button {
                            guard selectedStreamingRegion != region.code else { return }
                            selectedStreamingService = nil
                            selectedStreamingRegion = region.code
                        } label: {
                            Text(region.label)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(selectedStreamingRegion == region.code ? WatchlistColor.primaryText : WatchlistColor.secondaryText)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(selectedStreamingRegion == region.code ? WatchlistColor.surfaceElevated : WatchlistColor.surface, in: Capsule())
                                .overlay(Capsule().stroke(selectedStreamingRegion == region.code ? WatchlistColor.accent.opacity(0.55) : WatchlistColor.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }

            if isLoadingInternationalStreaming && internationalStreaming.isEmpty {
                ProgressView().tint(WatchlistColor.accent).padding(.horizontal, 20)
            } else if internationalStreaming.isEmpty {
                Text(internationalStreamingError ?? "No new streaming titles found for this region right now.")
                    .font(.system(size: 11))
                    .foregroundStyle(WatchlistColor.secondaryText)
                    .padding(.horizontal, 20)
            } else if streamingProviderShelves.isEmpty {
                Text(isLoadingInternationalStreaming ? "Loading streaming availability…" : (internationalStreamingProviderLookupFailed ? "Streaming availability could not be verified right now. Please try again later." : "No current subscription titles could be matched to providers."))
                    .font(.system(size: 11))
                    .foregroundStyle(WatchlistColor.secondaryText)
                    .padding(.horizontal, 20)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        Button {
                            selectedStreamingService = nil
                        } label: {
                            Text("All")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(selectedStreamingService == nil ? WatchlistColor.primaryText : WatchlistColor.secondaryText)
                                .padding(.horizontal, 13)
                                .frame(height: 42)
                                .background(selectedStreamingService == nil ? WatchlistColor.surfaceElevated : WatchlistColor.surface, in: Capsule())
                                .overlay(Capsule().stroke(selectedStreamingService == nil ? WatchlistColor.accent.opacity(0.65) : WatchlistColor.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        ForEach(streamingProviderShelves.map(\.service), id: \.rawValue) { service in
                            Button {
                                selectedStreamingService = service.rawValue
                            } label: {
                                Group {
                                    if let provider = internationalProviderCatalog.first(where: { HomeStreamingService.match($0.providerName) == service }),
                                       let logoURL = provider.logoURL {
                                        LazyImage(url: logoURL) { state in
                                            if let image = state.image {
                                                image.resizable().scaledToFit()
                                            } else {
                                                Text(String(service.displayName.prefix(2)).uppercased())
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundStyle(WatchlistColor.primaryText)
                                            }
                                        }
                                        .frame(width: 38, height: 38)
                                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    } else {
                                        Text(String(service.displayName.prefix(2)).uppercased())
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(WatchlistColor.primaryText)
                                            .frame(width: 38, height: 38)
                                    }
                                }
                                .padding(2)
                                .background(selectedStreamingService == service.rawValue ? WatchlistColor.surfaceElevated : WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(selectedStreamingService == service.rawValue ? WatchlistColor.accent.opacity(0.7) : WatchlistColor.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(service.displayName)
                        }
                    }
                    .padding(.horizontal, 20)
                }

                if selectedStreamingService == nil {
                    if isFullPage {
                        streamingReleaseGrid(allStreamingReleases)
                    } else {
                        streamingReleaseCarousel(Array(allStreamingReleases.prefix(5)))
                    }
                } else if visibleStreamingShelves.isEmpty {
                    Text("No new titles found for this provider in the selected region right now.")
                        .font(.system(size: 11))
                        .foregroundStyle(WatchlistColor.secondaryText)
                        .padding(.horizontal, 20)
                } else {
                    ForEach(visibleStreamingShelves) { shelf in
                        if isFullPage {
                            streamingReleaseGrid(shelf.releases)
                        } else {
                            streamingReleaseCarousel(Array(shelf.releases.prefix(5)))
                        }
                    }
                }
            }
        }
    }

    private func streamingReleaseGrid(_ releases: [HomeUpcomingRelease]) -> some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
            alignment: .center,
            spacing: 18
        ) {
            ForEach(releases) { release in
                NavigationLink { MediaDetailView(item: release.item) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        ZStack(alignment: .topLeading) {
                            MediaPosterTile(item: release.item, rank: nil, savedEntry: nil)
                            Text(release.kindLabel)
                                .font(.system(size: 7, weight: .heavy))
                                .tracking(0.45)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 4)
                                .background(WatchlistColor.accent.opacity(0.95), in: Capsule())
                                .padding(6)
                        }
                        .frame(width: 132)
                        Text(release.dateLabel)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(WatchlistColor.accent)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
    }

    private func streamingReleaseCarousel(_ releases: [HomeUpcomingRelease]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(releases) { release in
                    NavigationLink { MediaDetailView(item: release.item) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ZStack(alignment: .topLeading) {
                                MediaPosterTile(item: release.item, rank: nil, savedEntry: nil)
                                Text(release.kindLabel)
                                    .font(.system(size: 7, weight: .heavy))
                                    .tracking(0.45)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6).padding(.vertical, 4)
                                    .background(WatchlistColor.accent.opacity(0.95), in: Capsule())
                                    .padding(6)
                            }
                            .frame(width: 132)
                            Text(release.dateLabel)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(WatchlistColor.accent)
                                .lineLimit(1)
                        }
                        .frame(width: 132, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    @MainActor
    private func loadInternationalStreaming(region: String) async {
        guard TMDBConfiguration.isConfigured else { return }
        let requestID = UUID()
        internationalStreamingRequestID = requestID
        internationalStreaming = []
        internationalStreamingProviders = [:]
        cachedStreamingProviderShelves = []
        cachedAllStreamingReleases = []
        internationalProviderCatalog = []
        internationalStreamingProviderLookupFailed = false
        isLoadingInternationalStreaming = true
        internationalStreamingError = nil
        defer {
            if internationalStreamingRequestID == requestID { isLoadingInternationalStreaming = false }
        }
        do {
            let client = TMDBConfiguration.makeClient()
            async let movies = client.newlyStreamingMovies(region: region)
            async let series = client.newlyStreamingTelevision(region: region)
            async let movieProviders = try? client.availableWatchProviders(for: "movie", country: region)
            async let tvProviders = try? client.availableWatchProviders(for: "tv", country: region)
            let (movieItems, seriesItems, movieCatalog, tvCatalog) = try await (movies, series, movieProviders, tvProviders)
            // Validate ownership before publishing any result from this region.
            // A previous region request may finish after the user has switched
            // countries; even its provider catalogue must not leak into the new view.
            guard !Task.isCancelled,
                  internationalStreamingRequestID == requestID,
                  selectedStreamingRegion == region else { return }

            var providerByID: [Int: TMDBWatchProvider] = [:]
            for provider in (movieCatalog ?? []) + (tvCatalog ?? []) {
                providerByID[provider.providerID] = provider
            }
            internationalProviderCatalog = providerByID.values.sorted { $0.displayPriority < $1.displayPriority }
            var merged: [HomeUpcomingRelease] = []
            var seen = Set<String>()
            for (items, label) in [(movieItems, "MOVIE"), (seriesItems, "TV SHOW")] {
                for item in items where item.isAllowedForDiscovery && seen.insert(item.stableID).inserted {
                    let date = item.releaseDate ?? ""
                    merged.append(HomeUpcomingRelease(
                        item: item,
                        kindLabel: label,
                        dateLabel: Self.homeReleaseDate(date),
                        sortDate: date
                    ))
                }
            }
            let sorted = merged.sorted { $0.sortDate > $1.sortDate }
            internationalStreaming = sorted

            // Provider details are secondary: render the shelf immediately,
            // then hydrate a small first-page set concurrently.
            // Limit provider lookups to small batches. The TMDB actor can
            // service concurrent requests, but launching all 18 at once creates
            // an avoidable burst when the region changes or the home view refreshes.
            let visibleReleases = Array(sorted.prefix(36))
            for batchStart in stride(from: 0, to: visibleReleases.count, by: 6) {
                guard !Task.isCancelled,
                      internationalStreamingRequestID == requestID,
                      selectedStreamingRegion == region else { return }
                let batchEnd = min(batchStart + 6, visibleReleases.count)
                let batch = Array(visibleReleases[batchStart..<batchEnd])
                let batchResults = await withTaskGroup(of: (String, [TMDBWatchProvider], Bool).self) { group in
                    for release in batch {
                        group.addTask {
                            do {
                                let result = try await client.watchProviders(for: release.item, country: region)
                                return (release.id, result?.flatrate ?? [], false)
                            } catch {
                                return (release.id, [], true)
                            }
                        }
                    }

                    var results: [(String, [TMDBWatchProvider], Bool)] = []
                    for await result in group {
                        results.append(result)
                    }
                    return results
                }

                guard !Task.isCancelled,
                      internationalStreamingRequestID == requestID,
                      selectedStreamingRegion == region else { return }

                // Publish one state change per batch instead of one per title.
                // This avoids repeatedly rebuilding the large home view while
                // provider metadata is being hydrated.
                var updatedProviders = internationalStreamingProviders
                var hadLookupFailure = false
                for (stableID, providers, failed) in batchResults {
                    updatedProviders[stableID] = providers
                    hadLookupFailure = hadLookupFailure || failed
                }
                internationalStreamingProviders = updatedProviders
                rebuildStreamingPresentation(releases: sorted, providers: updatedProviders)
                if hadLookupFailure {
                    internationalStreamingProviderLookupFailed = true
                }
            }
        } catch {
            guard !Task.isCancelled, internationalStreamingRequestID == requestID, selectedStreamingRegion == region else { return }
            internationalStreamingError = "Streaming availability could not be loaded right now."
        }
    }

    @MainActor
    private func captureRecentlyAvailableResult(
        _ operation: @Sendable () async throws -> [MediaItem]
    ) async -> Result<[MediaItem], Error> {
        do {
            return .success(try await operation())
        } catch {
            return .failure(error)
        }
    }

    @MainActor
    private func loadRecentlyAvailable(force: Bool = false) async {
        guard TMDBConfiguration.isConfigured,
              force || (!isLoadingRecentlyAvailable && recentlyAvailable.isEmpty) else { return }
        let requestID = UUID()
        recentlyAvailableRequestID = requestID
        homeRecentlyAvailableProviders = [:]
        homeRecentlyAvailableProviderFailures = []
        isLoadingRecentlyAvailableProviders = false
        recentlyAvailableLoadHadFailures = false
        isLoadingRecentlyAvailable = true
        defer {
            if recentlyAvailableRequestID == requestID {
                isLoadingRecentlyAvailable = false
            }
        }
        let client = TMDBConfiguration.makeClient()
        async let cinema = captureRecentlyAvailableResult { try await client.nowPlayingMovies() }
        async let streamingMovies = captureRecentlyAvailableResult { try await client.newlyStreamingMovies() }
        async let streamingSeries = captureRecentlyAvailableResult { try await client.newlyStreamingTelevision() }
        let (cinemaResult, movieResult, seriesResult) = await (cinema, streamingMovies, streamingSeries)
        guard !Task.isCancelled, recentlyAvailableRequestID == requestID else { return }

        // Preserve any successful catalogue responses, but don't present three
        // failed requests as a legitimate empty regional catalogue.
        let results = [cinemaResult, movieResult, seriesResult]
        recentlyAvailableLoadHadFailures = results.contains { if case .failure = $0 { return true }; return false }
        let cinemaItems = try? cinemaResult.get()
        let movieItems = try? movieResult.get()
        let seriesItems = try? seriesResult.get()
        var merged: [HomeUpcomingRelease] = []
        var seen = Set<String>()
        func append(_ items: [MediaItem]?, label: String) {
            for item in items ?? [] where seen.insert(item.stableID).inserted {
                let dateText = item.releaseDate ?? ""
                merged.append(
                    HomeUpcomingRelease(
                        item: item,
                        kindLabel: label,
                        dateLabel: Self.homeReleaseDate(dateText),
                        sortDate: dateText
                    )
                )
            }
        }
        append(cinemaItems, label: "NEW IN THEATRES")
        append(movieItems, label: "NEW ON STREAMING")
        append(seriesItems, label: "NEW SERIES")
        let sorted = merged
            .filter { !$0.sortDate.isEmpty }
            .sorted { $0.sortDate > $1.sortDate }
        recentlyAvailable = sorted
        await loadHomeRecentlyAvailableProviders(for: Array(sorted.prefix(16)), client: client, requestID: requestID)
    }

    @MainActor
    private func loadHomeRecentlyAvailableProviders(
        for releases: [HomeUpcomingRelease],
        client: TMDBClient,
        requestID: UUID
    ) async {
        guard !releases.isEmpty else {
            homeRecentlyAvailableProviders = [:]
            isLoadingRecentlyAvailableProviders = false
            return
        }
        isLoadingRecentlyAvailableProviders = true
        defer {
            if recentlyAvailableRequestID == requestID {
                isLoadingRecentlyAvailableProviders = false
            }
        }

        // Keep Home's provider state independent from the full Streaming page.
        // Small batches limit TMDB request bursts while still hydrating visible cards.
        var resolved: [String: [TMDBWatchProvider]] = [:]
        for batchStart in stride(from: 0, to: releases.count, by: 4) {
            guard !Task.isCancelled, recentlyAvailableRequestID == requestID else { return }
            let batchEnd = min(batchStart + 4, releases.count)
            let batch = Array(releases[batchStart..<batchEnd])
            let results = await withTaskGroup(of: (String, [TMDBWatchProvider], Bool).self) { group in
                for release in batch {
                    group.addTask {
                        do {
                            let result = try await client.watchProviders(for: release.item, country: "SE")
                            return (release.id, result?.flatrate ?? [], false)
                        } catch is CancellationError {
                            // Parent cancellation is checked after the task group;
                            // cancellation is not a provider lookup failure.
                            return (release.id, [], false)
                        } catch {
                            return (release.id, [], true)
                        }
                    }
                }
                var values: [(String, [TMDBWatchProvider], Bool)] = []
                for await value in group { values.append(value) }
                return values
            }
            guard !Task.isCancelled, recentlyAvailableRequestID == requestID else { return }
            for (stableID, providers, failed) in results {
                resolved[stableID] = providers
                if failed {
                    homeRecentlyAvailableProviderFailures.insert(stableID)
                } else {
                    homeRecentlyAvailableProviderFailures.remove(stableID)
                }
            }
            homeRecentlyAvailableProviders = resolved
        }
    }

    private var upcomingReleaseSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("THEATRES · STREAMING · TV")
                        .font(.system(size: 8, weight: .heavy))
                        .tracking(1.6)
                        .foregroundStyle(WatchlistColor.accent)
                    Text("Coming Soon")
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                        .foregroundStyle(WatchlistColor.primaryText)
                }
                Spacer()
                Button(action: onCalendar) {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar")
                            .font(.system(size: 13, weight: .bold))
                        Text("Calendar")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundStyle(WatchlistColor.accent)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(WatchlistColor.accent.opacity(0.12), in: Capsule())
                    .overlay(Capsule().stroke(WatchlistColor.accent.opacity(0.35), lineWidth: 1))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open release calendar")
            }
            .padding(.horizontal, 20)

            if isLoadingUpcomingReleases && upcomingReleases.isEmpty {
                ProgressView().tint(WatchlistColor.accent).padding(.horizontal, 20)
            } else if visibleUpcomingReleases.isEmpty {
                Text("Upcoming releases appear here when dates are available for your region.")
                    .font(.system(size: 11))
                    .foregroundStyle(WatchlistColor.secondaryText)
                    .padding(.horizontal, 20)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 13) {
                        ForEach(Array(visibleUpcomingReleases.prefix(12).enumerated()), id: \.element.id) { index, release in
                            NavigationLink { MediaDetailView(item: release.item) } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    ZStack(alignment: .topLeading) {
                                        MediaPosterTile(item: release.item, rank: index + 1, savedEntry: nil)
                                        Text(release.kindLabel.uppercased())
                                            .font(.system(size: 7, weight: .heavy))
                                            .tracking(0.7)
                                            .foregroundStyle(Color.white)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 5)
                                            .background(WatchlistColor.accent.opacity(0.94), in: Capsule())
                                            .padding(7)
                                    }
                                    .frame(width: 132)
                                    Text(release.dateLabel)
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(WatchlistColor.accent)
                                        .lineLimit(1)
                                }
                                .frame(width: 126, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    @MainActor
    private func loadUpcomingReleases(force: Bool = false) async {
        guard TMDBConfiguration.isConfigured,
              force || (!isLoadingUpcomingReleases && upcomingReleases.isEmpty) else { return }
        let requestID = UUID()
        upcomingReleasesRequestID = requestID
        isLoadingUpcomingReleases = true
        defer {
            if upcomingReleasesRequestID == requestID {
                isLoadingUpcomingReleases = false
            }
        }
        let client = TMDBConfiguration.makeClient()
        async let cinema = try? client.upcomingMovies()
        async let streaming = try? client.upcomingDigitalMovies()
        async let series = try? client.upcomingTelevisionPremieres()
        let (cinemaItems, streamingItems, seriesItems) = await (cinema, streaming, series)
        guard !Task.isCancelled, upcomingReleasesRequestID == requestID else { return }
        var merged: [HomeUpcomingRelease] = []
        var seen = Set<String>()
        func append(_ items: [MediaItem]?, label: String) {
            for item in items ?? [] where seen.insert(item.stableID).inserted {
                let dateText = item.releaseDate ?? ""
                merged.append(HomeUpcomingRelease(item: item, kindLabel: label, dateLabel: Self.homeReleaseDate(dateText), sortDate: dateText))
            }
        }
        append(cinemaItems, label: "BIO")
        append(streamingItems, label: "STREAMING")
        append(seriesItems, label: "TV SHOW")
        upcomingReleases = merged
            .filter { !$0.sortDate.isEmpty }
            .sorted { $0.sortDate < $1.sortDate }
    }

    private static func homeReleaseDate(_ raw: String) -> String {
        let input = DateFormatter()
        input.locale = Locale(identifier: "en_US_POSIX")
        input.dateFormat = "yyyy-MM-dd"
        guard let date = input.date(from: raw) else { return "Date not confirmed" }
        return date.formatted(.dateTime.locale(Locale(identifier: "en_001")).day().month(.abbreviated)).uppercased()
    }

    private var premieres: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("COMING SOON")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.5)
                        .foregroundStyle(WatchlistColor.accent)
                    Text("Release Calendar")
                        .font(.system(size: 19, weight: .semibold, design: .serif))
                        .foregroundStyle(WatchlistColor.primaryText)
                }
                Spacer()
                Button(action: onCalendar) {
                    HStack(spacing: 5) {
                        Text("See all")
                        Image(systemName: "arrow.right")
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WatchlistColor.accent)
                }
                .buttonStyle(.plain)
            }
            Button(action: onCalendar) {
                HStack(spacing: 12) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(WatchlistColor.accent)
                        .frame(width: 42, height: 42)
                        .background(WatchlistColor.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Upcoming movie and TV premieres")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WatchlistColor.primaryText)
                            .multilineTextAlignment(.leading)
                        Text("Explore release dates in the calendar.")
                            .font(.system(size: 10))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WatchlistColor.mutedText)
                }
                .padding(14)
                .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(WatchlistColor.hairline, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
    }

    private func comingSoon(entries: [LibraryEntry]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink(destination: SavedForLaterCollectionView()) {
                HStack(alignment: .bottom) {
                    sectionHeading("My List", eyebrow: "SAVED FOR LATER", trailing: "\(entries.count) SAVED")
                    Image(systemName: "arrow.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WatchlistColor.accent)
                        .padding(.trailing, 20)
                        .padding(.bottom, 8)
                }
            }
            .buttonStyle(.plain)
            if entries.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "bookmark")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(WatchlistColor.accent)
                        .frame(width: 38, height: 38)
                        .background(WatchlistColor.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Your list is waiting for titles")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Save movies and TV shows to watch later and they will appear here.")
                            .font(.system(size: 11))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(WatchlistColor.hairline, lineWidth: 1))
                .padding(.horizontal, 20)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 13) {
                        ForEach(Array(entries.prefix(12).enumerated()), id: \.element.stableID) { index, entry in
                            NavigationLink { MediaDetailView(item: entry.mediaItem) } label: {
                                MediaPosterTile(item: entry.mediaItem, rank: index + 1, savedEntry: entry)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    private func sectionHeading(_ title: String, eyebrow: String, trailing: String) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 5) {
                Text(eyebrow)
                    .font(.system(size: 8, weight: .bold))
                    .tracking(1.8)
                    .foregroundStyle(WatchlistColor.accent)
                Text(title)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .tracking(-0.55)
                    .foregroundStyle(WatchlistColor.primaryText)
            }
            Spacer()
            Text(trailing)
                .font(.system(size: 9, weight: .bold))
                .tracking(0.65)
                .foregroundStyle(WatchlistColor.secondaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(WatchlistColor.surface, in: Capsule())
                .overlay(Capsule().stroke(WatchlistColor.hairline, lineWidth: 1))
        }
        .padding(.horizontal, 20)
    }
}


private struct UpNextEpisodeCard: View {
    let entry: LibraryEntry
    let episode: TVEpisode?

    var body: some View {
        HStack(spacing: 12) {
            LibraryHomePoster(entry: entry, width: 58, height: 82)
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(WatchlistColor.primaryText)
                    .lineLimit(1)
                if let episode {
                    Text(episode.displayCode.uppercased())
                        .font(.system(size: 8, weight: .bold))
                        .tracking(0.9)
                        .foregroundStyle(WatchlistColor.accent)
                    Text(episode.name)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(WatchlistColor.secondaryText)
                        .lineLimit(2)
                } else {
                    Text("Next Episode")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(WatchlistColor.secondaryText)
                }
                Label("View series", systemImage: "play.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(WatchlistColor.accent)
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(width: 245, height: 106, alignment: .leading)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(WatchlistColor.hairline, lineWidth: 1))
    }
}


private struct ContinueWatchingCard: View {
    let entry: LibraryEntry

    var body: some View {
        HStack(spacing: 14) {
            LibraryHomePoster(entry: entry, width: 88, height: 124)
                .overlay(alignment: .bottomLeading) {
                    LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
            VStack(alignment: .leading, spacing: 8) {
                Text(entry.mediaKind == "movie" ? "CONTINUE MOVIE" : "CONTINUE SERIES")
                    .font(.system(size: 8, weight: .heavy))
                    .tracking(1.25)
                    .foregroundStyle(WatchlistColor.accent)
                Text(entry.title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(WatchlistColor.primaryText)
                    .lineLimit(2)
                Label("Watching", systemImage: "play.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(WatchlistColor.secondaryText)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: "arrow.right.circle.fill")
                        .foregroundStyle(WatchlistColor.accent)
                    Text("Continue Watching")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(WatchlistColor.primaryText)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(width: 330, height: 148, alignment: .leading)
        .background(
            LinearGradient(colors: [WatchlistColor.surfaceElevated, WatchlistColor.surface], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(WatchlistColor.hairline, lineWidth: 1))
    }
}

private struct LibraryHomePoster: View {
    let entry: LibraryEntry
    var width: CGFloat = 48
    var height: CGFloat = 66

    var body: some View {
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
                // Match the actual poster size at 3× instead of using one
                // oversized decode target for both compact and larger library cards.
                .processors([ImageProcessors.Resize(
                    size: CGSize(width: width * 3, height: height * 3),
                    contentMode: .aspectFill
                )])
            .onDisappear(.lowerPriority)
            } else {
                placeholder
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    private var artworkLoadFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 16, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: entry.mediaKind == "movie" ? "film" : "tv")
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }
}

private struct MediaPosterTile: View {
    let item: MediaItem
    let rank: Int?
    let savedEntry: LibraryEntry?

    @Environment(\.modelContext) private var modelContext
    @State private var actionError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                posterArtwork
                LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .center, endPoint: .bottom)
                if let rank {
                    Text(String(format: "%02d", rank))
                        .font(.system(size: 31, weight: .black, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(11)
                }
            }
            .frame(width: 132, height: 184)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.white.opacity(0.10), lineWidth: 1))

            Text(item.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText)
                .lineLimit(1)
            HStack(spacing: 5) {
                Text(item.kind.displayName.uppercased())
                if item.voteAverage > 0 {
                    Text("·")
                    Image(systemName: "star.fill")
                        .foregroundStyle(WatchlistColor.accent)
                    Text(String(format: "%.1f", item.voteAverage))
                }
            }
            .font(.system(size: 8, weight: .bold))
            .tracking(0.5)
            .foregroundStyle(WatchlistColor.mutedText)
            .lineLimit(1)
        }
        .frame(width: 132, alignment: .leading)
        .accessibilityElement(children: .combine)
        .contentShape(Rectangle())
        .contextMenu {
            Button {
                toggleFavorite()
            } label: {
                Label(savedEntry?.isFavorite == true ? "Remove from Favourites" : "Add to Favourites",
                      systemImage: savedEntry?.isFavorite == true ? "heart.slash" : "heart")
            }

            Menu("Change Status") {
                ForEach(LibraryStatus.allCases) { status in
                    Button {
                        setStatus(status)
                    } label: {
                        Label(status.title, systemImage: status.symbol)
                    }
                }
            }

            if savedEntry != nil {
                Button(role: .destructive) {
                    removeFromLibrary()
                } label: {
                    Label("Remove from My List", systemImage: "trash")
                }
            }
        }
        .alert("Couldn’t Save Changes", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "An unexpected error occurred.")
        }
    }

    private func toggleFavorite() {
        let entry = savedEntry ?? LibraryEntry(item: item)
        let isNew = savedEntry == nil
        let previousFavorite = entry.isFavorite
        let previousUpdatedAt = entry.dateUpdated
        if isNew { modelContext.insert(entry) }
        entry.isFavorite.toggle()
        entry.dateUpdated = .now
        do {
            try modelContext.save()
            actionError = nil
        } catch {
            if isNew { modelContext.delete(entry) }
            else {
                entry.isFavorite = previousFavorite
                entry.dateUpdated = previousUpdatedAt
            }
            actionError = error.localizedDescription
        }
    }

    private func setStatus(_ status: LibraryStatus) {
        let entry = savedEntry ?? LibraryEntry(item: item, status: status)
        let isNew = savedEntry == nil
        let previousStatus = entry.statusRawValue
        let previousUpdatedAt = entry.dateUpdated
        if isNew { modelContext.insert(entry) }
        entry.status = status
        entry.dateUpdated = .now
        do {
            try modelContext.save()
            actionError = nil
        } catch {
            if isNew { modelContext.delete(entry) }
            else {
                entry.statusRawValue = previousStatus
                entry.dateUpdated = previousUpdatedAt
            }
            actionError = error.localizedDescription
        }
    }

    private func removeFromLibrary() {
        guard let entry = savedEntry else { return }
        modelContext.delete(entry)
        do {
            try modelContext.save()
            actionError = nil
        } catch {
            modelContext.insert(entry)
            actionError = error.localizedDescription
        }
    }

    @ViewBuilder
    private var posterArtwork: some View {
        if let url = item.posterURL ?? item.backdropURL {
            LazyImage(url: url) { state in
                if let image = state.image {
                    image.resizable().scaledToFill()
                } else if state.error != nil {
                    artworkLoadFailurePlaceholder
                } else {
                    placeholder.overlay { ProgressView().tint(.white.opacity(0.7)) }
                }
            }
            .processors([ImageProcessors.Resize(size: CGSize(width: 396, height: 552), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
            .frame(width: 132, height: 184)
            .clipped()
        } else {
            placeholder
        }
    }

    private var artworkLoadFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
            .frame(width: 132, height: 184)
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(WatchlistColor.surfaceElevated.gradient)
            .overlay {
                Image(systemName: item.kind == .movie ? "film" : "tv")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
            .frame(width: 132, height: 184)
    }
}

private struct PremiereRow: View {
    let day: String
    let month: String
    let title: String
    let detail: String
    let kind: String

    var body: some View {
        HStack(spacing: 13) {
            VStack(spacing: 2) {
                Text(month)
                    .font(.system(size: 8, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(WatchlistColor.accent)
                Text(day)
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .foregroundStyle(WatchlistColor.primaryText)
            }
            .frame(width: 40)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WatchlistColor.primaryText)
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(WatchlistColor.secondaryText)
            }

            Spacer(minLength: 4)

            Text(kind)
                .font(.system(size: 8, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(WatchlistColor.warmHighlight)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(WatchlistColor.warmHighlight.opacity(0.10), in: Capsule())
        }
        .padding(.vertical, 14)
    }
}


private struct SavedForLaterCollectionView: View {
    @Query(sort: \LibraryEntry.dateAdded, order: .reverse) private var libraryEntries: [LibraryEntry]

    private var entries: [LibraryEntry] {
        libraryEntries.filter { $0.status == .wantToWatch || $0.status == .monitoring }
    }

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            if entries.isEmpty {
                ContentUnavailableView(
                    "Your List Is Empty",
                    systemImage: "bookmark",
                    description: Text("Titles you save for later will appear here.")
                )
                .foregroundStyle(WatchlistColor.secondaryText)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(entries) { entry in
                            NavigationLink(destination: MediaDetailView(item: entry.mediaItem)) {
                                HStack(spacing: 13) {
                                    Group {
                                        if let url = entry.mediaItem.posterURL {
                                            LazyImage(url: url) { state in
                                                if let image = state.image {
                                                    image.resizable().scaledToFill()
                                                } else { posterPlaceholder }
                                            }
                                            .onDisappear(.lowerPriority)
                                        } else { posterPlaceholder }
                                    }
                                    .frame(width: 66, height: 96)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(entry.title)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(WatchlistColor.primaryText)
                                            .lineLimit(2)
                                        Text(entry.mediaKind == MediaKind.television.rawValue ? "TV SHOW" : "MOVIE")
                                            .font(.system(size: 9, weight: .bold))
                                            .tracking(1.2)
                                            .foregroundStyle(WatchlistColor.accent)
                                        if let date = entry.releaseDate, !date.isEmpty {
                                            Text(String(date.prefix(4)))
                                                .font(.system(size: 11))
                                                .foregroundStyle(WatchlistColor.secondaryText)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(WatchlistColor.mutedText)
                                }
                                .padding(11)
                                .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(WatchlistColor.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(18)
                }
            }
        }
        .navigationTitle("My List")
        .navigationBarTitleDisplayMode(.large)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private var posterPlaceholder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: "film")
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }
}


private struct HomeUpcomingRelease: Identifiable {
    let item: MediaItem
    let kindLabel: String
    let dateLabel: String
    let sortDate: String
    var id: String { item.stableID }
}

private enum HomeStreamingService: Int, CaseIterable {
    case netflix
    case hbo
    case disney
    case discovery
    case primeVideo
    case showtime
    case appleTV
    case britbox
    case viaplay
    case skyShowtime
    case paramountPlus
    case mubi
    case crunchyroll
    case tv4Play
    case tele2Play
    case sfAnytime
    case rakutenTV

    var displayName: String {
        switch self {
        case .netflix: "Netflix"
        case .hbo: "HBO Max"
        case .disney: "Disney+"
        case .discovery: "Discovery+"
        case .primeVideo: "Prime Video"
        case .showtime: "Showtime"
        case .appleTV: "Apple TV+"
        case .britbox: "BritBox"
        case .viaplay: "Viaplay"
        case .skyShowtime: "SkyShowtime"
        case .paramountPlus: "Paramount+"
        case .mubi: "MUBI"
        case .crunchyroll: "Crunchyroll"
        case .tv4Play: "TV4 Play"
        case .tele2Play: "Tele2 Play"
        case .sfAnytime: "SF Anytime"
        case .rakutenTV: "Rakuten TV"
        }
    }

    static func match(_ providerName: String) -> HomeStreamingService? {
        let normalized = providerName.lowercased().filter { $0.isLetter || $0.isNumber }
        switch normalized {
        case "netflix":
            return .netflix
        case "hbo", "hbomax", "max":
            return .hbo
        case "disney", "disneyplus":
            return .disney
        case "discovery", "discoveryplus":
            return .discovery
        case "primevideo", "amazonprimevideo":
            return .primeVideo
        case "showtime":
            return .showtime
        case "appletv", "appletvplus":
            return .appleTV
        case "britbox":
            return .britbox
        case "viaplay":
            return .viaplay
        case "skyshowtime":
            return .skyShowtime
        case "paramount", "paramountplus":
            return .paramountPlus
        case "mubi":
            return .mubi
        case "crunchyroll":
            return .crunchyroll
        case "tv4play":
            return .tv4Play
        case "tele2play":
            return .tele2Play
        case "sfanytime":
            return .sfAnytime
        case "rakutentv":
            return .rakutenTV
        default:
            return nil
        }
    }
}

private struct HomeStreamingProviderShelf: Identifiable {
    let provider: TMDBWatchProvider
    let service: HomeStreamingService
    var releases: [HomeUpcomingRelease]
    var id: Int { service.rawValue }
}


private struct StreamingCatalogPage: View {
    let content: AnyView
    @Binding var region: String
    let load: (String) async -> Void
    let refresh: () async -> Void

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                content
                    .padding(.top, 18)
                    .padding(.bottom, 36)
            }
            .refreshable {
                await refresh()
            }
        }
        .navigationTitle("Streaming")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(WatchlistColor.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task(id: region) {
            await load(region)
        }
    }
}
