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

struct ProgressDashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \LibraryEntry.dateUpdated, order: .reverse) private var entries: [LibraryEntry]
    @Query(filter: #Predicate<EpisodeProgress> { $0.isWatched }) private var watchedProgress: [EpisodeProgress]
    @Query(sort: [SortDescriptor(\CachedNextEpisode.seriesID), SortDescriptor(\CachedNextEpisode.seasonNumber), SortDescriptor(\CachedNextEpisode.episodeNumber)]) private var cachedNextEpisodes: [CachedNextEpisode]
    @State private var nextEpisodes: [Int: TVEpisode] = [:]
    @State private var isLoading = true
    @State private var episodeLoadRequestID = UUID()
    @State private var refreshedSeriesIDs: Set<Int> = []
    @State private var recentlyAdvancedSeriesIDs: [Int] = []
    @State private var selectedSegment = 0
    @State private var searchText = ""
    @State private var loadError: String?
    @AppStorage("watchlist.returnWatch.ids") private var returnWatchIDsRaw = ""

    private func makeSeriesEntries() -> [LibraryEntry] {
        // The SwiftData query already returns newest library updates first.
        // Do not regroup and sort the complete watched-history table on every
        // SwiftUI render; that work made a single checkmark stall the list.
        entries.filter {
            ($0.mediaKind == "tv" || $0.mediaKind == "television") &&
            ($0.status == .watching || $0.status == .monitoring)
        }
    }
    private var movieEntries: [LibraryEntry] {
        entries.filter { $0.mediaKind == "movie" && $0.status == .wantToWatch && (searchText.isEmpty || $0.title.localizedCaseInsensitiveContains(searchText)) }
    }

    var body: some View {
        // Derive the ordered queue once per render and share it with both the
        // task identity and visible list. Previously each reference rebuilt the
        // watched-date dictionary and sorted the full series collection again.
        let queueEntries = makeSeriesEntries()
        let queueRequestKey = queueEntries.map(\.tmdbID).sorted().map(String.init).joined(separator: ",")

        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 22) {
                    header
                    HStack(spacing: 8) {
                        segment("Avsnitt", value: 0)
                        segment("Filmer", value: 1)
                    }.padding(.horizontal, 20)
                    if selectedSegment == 0 { episodeQueue(entries: queueEntries) } else { movieQueue }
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
        .task(id: queueRequestKey) { await loadNextEpisodes() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                Text("DIN TITTNING").font(.system(size: 9, weight: .bold)).tracking(2).foregroundStyle(WatchlistColor.accent)
                Text("Progress").font(.system(size: 34, weight: .bold, design: .rounded)).tracking(-1).foregroundStyle(WatchlistColor.primaryText)
                Text("Dina nästa avsnitt och filmer – redo när du är det.").font(.system(size: 12)).foregroundStyle(WatchlistColor.secondaryText)
            }
            HStack(spacing: 10) {
                Label("\(nextEpisodes.count) redo", systemImage: "play.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WatchlistColor.accent)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 2)
                NavigationLink { WatchStatsView() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chart.bar.xaxis")
                        Text("Statistik").lineLimit(1).fixedSize()
                    }
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(WatchlistColor.primaryText)
                    .padding(.horizontal, 10).padding(.vertical, 10)
                    .background(WatchlistColor.accent.opacity(0.14), in: Capsule())
                    .overlay(Capsule().stroke(WatchlistColor.accent.opacity(0.45), lineWidth: 1))
                }
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Öppna statistik och årsöversikt")
                NavigationLink { EpisodeHistoryView() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath")
                        Text("Historik").lineLimit(1).fixedSize()
                    }
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(WatchlistColor.primaryText)
                    .padding(.horizontal, 10).padding(.vertical, 10)
                    .background(WatchlistColor.accent.opacity(0.14), in: Capsule())
                    .overlay(Capsule().stroke(WatchlistColor.accent.opacity(0.45), lineWidth: 1))
                }
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Öppna avsnittshistorik")
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(WatchlistColor.surface.opacity(0.85), in: Capsule())
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [WatchlistColor.surfaceElevated, WatchlistColor.surface, WatchlistColor.background], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(alignment: .topTrailing) {
                    Circle().fill(WatchlistColor.accent.opacity(0.14)).frame(width: 150, height: 150).blur(radius: 42).offset(x: 45, y: -55)
                }
        }
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(WatchlistColor.hairline.opacity(0.7), lineWidth: 1))
        .shadow(color: WatchlistColor.accent.opacity(0.08), radius: 20, y: 8)
        .padding(.horizontal, 20)
    }

    private func segment(_ title: String, value: Int) -> some View {
        Button { selectedSegment = value } label: {
            Text(title).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(selectedSegment == value ? WatchlistColor.accent : WatchlistColor.secondaryText)
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(selectedSegment == value ? WatchlistColor.accent.opacity(0.12) : WatchlistColor.surface, in: Capsule())
                .overlay(Capsule().stroke(selectedSegment == value ? WatchlistColor.accent.opacity(0.65) : WatchlistColor.hairline, lineWidth: 1))
        }.buttonStyle(.plain)
    }

    private func episodeQueue(entries: [LibraryEntry]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("NÄSTA TILLGÄNGLIGA AVSNITT", count: nextEpisodes.count)
            if isLoading && nextEpisodes.isEmpty { ProgressView().tint(WatchlistColor.accent).frame(maxWidth: .infinity).padding(35) }
            else if nextEpisodes.isEmpty { emptyState("Inga tillgängliga avsnitt just nu", detail: "När nya avsnitt släpps eller en serie får en ny säsong dyker nästa avsnitt upp här.") }
            else {
                // Keep the series just advanced by a watched action at the top.
                // Remaining rows retain the library's existing recency order.
                let availableEntries = entries.filter {
                    nextEpisodes[$0.tmdbID] != nil &&
                    (searchText.isEmpty || $0.title.localizedCaseInsensitiveContains(searchText))
                }
                let prioritizedEntries = recentlyAdvancedSeriesIDs.compactMap { seriesID in
                    availableEntries.first { $0.tmdbID == seriesID }
                }
                let prioritizedIDs = Set(prioritizedEntries.map(\.tmdbID))
                let orderedEntries = prioritizedEntries + availableEntries.filter {
                    !prioritizedIDs.contains($0.tmdbID)
                }
                LazyVStack(spacing: 12) {
                    ForEach(orderedEntries) { entry in
                        if let episode = nextEpisodes[entry.tmdbID] { episodeRow(entry, episode: episode) }
                    }
                }
            }
            if let loadError { Text(loadError).font(.system(size: 10)).foregroundStyle(WatchlistColor.secondaryText) }
        }.padding(.horizontal, 20)
    }

    private var movieQueue: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("FILMER ATT SE", count: movieEntries.count)
            if movieEntries.isEmpty { emptyState("Din filmlista är tom", detail: "Filmer du lägger till med statusen Vill se hamnar här.") }
            else {
                LazyVStack(spacing: 12) {
                    ForEach(movieEntries) { entry in
                        HStack(spacing: 13) {
                            NavigationLink { MediaDetailView(item: entry.mediaItem) } label: {
                                HStack(spacing: 13) {
                                    poster(entry)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(entry.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(WatchlistColor.primaryText).lineLimit(2)
                                        Text(entry.releaseDate?.prefix(4).description ?? "Film").font(.system(size: 10)).foregroundStyle(WatchlistColor.secondaryText)
                                        Text("Vill se").font(.system(size: 10, weight: .semibold)).foregroundStyle(WatchlistColor.accent)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.right").foregroundStyle(WatchlistColor.mutedText)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Button {
                                markMovieWatched(entry)
                            } label: {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 27, weight: .light))
                                    .foregroundStyle(WatchlistColor.accent)
                                    .frame(width: 38, height: 48)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Markera \(entry.title) som sedd")
                        }
                        .padding(11)
                        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 13))
                    }
                }
            }
        }.padding(.horizontal, 20)
    }

    private func episodeRow(_ entry: LibraryEntry, episode: TVEpisode) -> some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                poster(entry)
                LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .center, endPoint: .bottom)
                    .frame(width: 76, height: 108)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text("NU")
                    .font(.system(size: 8, weight: .heavy, design: .rounded)).tracking(1)
                    .foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 4)
                    .background(WatchlistColor.accent, in: Capsule()).padding(6)
            }
            .frame(width: 76, height: 108, alignment: .leading)
            .clipped()
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.title).font(.system(size: 14, weight: .bold)).foregroundStyle(WatchlistColor.primaryText).lineLimit(1)
                Text(episode.displayCode).font(.system(size: 10, weight: .heavy, design: .rounded)).foregroundStyle(WatchlistColor.accent)
                Text(episode.name).font(.system(size: 10, weight: .medium)).foregroundStyle(WatchlistColor.secondaryText).lineLimit(1)
                if let airDate = episode.airDate, let dateLabel = Self.displayEpisodeDate(airDate) {
                    Label(dateLabel, systemImage: "calendar")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(WatchlistColor.accent)
                        .lineLimit(1).minimumScaleFactor(0.85)
                }
                if let runtime = episode.runtime { Label("\(runtime) min", systemImage: "clock").font(.system(size: 9)).foregroundStyle(WatchlistColor.mutedText).lineLimit(1) }
            }
            Spacer(minLength: 0)
            Button {
                markWatched(entry: entry, episode: episode)
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(WatchlistColor.accent, WatchlistColor.accent.opacity(0.14))
                    .font(.system(size: 29, weight: .light))
                    .contentTransition(.symbolEffect(.replace))
            }.buttonStyle(.plain).accessibilityLabel("Markera \(episode.displayCode) som sett")
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [WatchlistColor.surfaceElevated, WatchlistColor.surface], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(WatchlistColor.hairline.opacity(0.75), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
        .transition(.opacity)
    }

    // Reuse formatters instead of allocating two Foundation formatters for
    // every visible queue row during scrolling and view recomputation.
    private static let episodeDateParser: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter
    }()

    private static let episodeDateLabelFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "sv_SE")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "d MMM yyyy"
        return formatter
    }()

    private static func displayEpisodeDate(_ isoDate: String) -> String? {
        guard let date = episodeDateParser.date(from: isoDate),
              episodeDateParser.string(from: date) == isoDate else { return nil }
        let label = episodeDateLabelFormatter.string(from: date)
        let today = Calendar(identifier: .gregorian).startOfDay(for: .now)
        let episodeDay = Calendar(identifier: .gregorian).startOfDay(for: date)
        return episodeDay > today ? "Kommer \(label)" : "Släppt \(label)"
    }

    private func poster(_ entry: LibraryEntry) -> some View {
        Group {
            if let url = entry.mediaItem.posterURL {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else if state.error != nil {
                        artworkLoadFailurePlaceholder
                    } else {
                        posterPlaceholder
                    }
                }
                .processors([ImageProcessors.Resize(size: CGSize(width: 228, height: 324), contentMode: .aspectFill)])
                .onDisappear(.lowerPriority)
            } else { posterPlaceholder }
        }.frame(width: 76, height: 108, alignment: .center)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .fixedSize(horizontal: true, vertical: true)
    }

    private var artworkLoadFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 14, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }

    private var posterPlaceholder: some View { RoundedRectangle(cornerRadius: 8).fill(WatchlistColor.surfaceElevated).overlay(Image(systemName: "tv").foregroundStyle(WatchlistColor.mutedText)) }

    private func sectionTitle(_ title: String, count: Int) -> some View {
        HStack { Text(title).font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(WatchlistColor.mutedText); Spacer(); Text(String(count)).font(.system(size: 11, weight: .semibold)).foregroundStyle(WatchlistColor.secondaryText) }
    }

    private func emptyState(_ title: String, detail: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "play.rectangle").font(.system(size: 28, weight: .light)).foregroundStyle(WatchlistColor.accent)
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(WatchlistColor.primaryText)
            Text(detail).font(.system(size: 11)).foregroundStyle(WatchlistColor.secondaryText).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(28).background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))
    }

    @MainActor private func loadNextEpisodes(refreshRemote: Bool = true) async {
        let requestID = UUID()
        episodeLoadRequestID = requestID
        loadError = nil

        let watched = Set(watchedProgress.map(\.stableID))
        let queueEntries = makeSeriesEntries()
        // SwiftData supplies this cache in series/season/episode order, so
        // grouping it no longer requires sorting the entire cache on the UI actor.
        let cacheBySeries = Dictionary(grouping: cachedNextEpisodes, by: \.seriesID)
        let now = Date.now
        let cacheLifetime: TimeInterval = 12 * 60 * 60
        var result: [Int: TVEpisode] = [:]
        var needsRefresh: [LibraryEntry] = []

        // All fetched season episodes are stored locally. Select the next
        // unwatched episode from that cache before deciding whether TMDB is needed.
        for entry in queueEntries {
            let cached = cacheBySeries[entry.tmdbID] ?? []
            // cacheBySeries is already ordered by season and episode.
            if let next = cached.first(where: { row in
                let key = EpisodeProgress.makeStableID(seriesID: entry.tmdbID, seasonNumber: row.seasonNumber, episodeNumber: row.episodeNumber)
                let released = row.airDate.map { UpcomingDateFormatting.isOnOrBefore($0, today: Self.todayISODate) } == true
                return !watched.contains(key) && released && row.episodeNumber > 0
            }) {
                result[entry.tmdbID] = next.episode
            }
            let newestFetch = cached.map(\.fetchedAt).max()
            if refreshRemote,
               !refreshedSeriesIDs.contains(entry.tmdbID),
               (cached.isEmpty || newestFetch.map({ now.timeIntervalSince($0) >= cacheLifetime }) ?? true) {
                needsRefresh.append(entry)
            }
        }
        nextEpisodes = result

        guard !needsRefresh.isEmpty, TMDBConfiguration.isConfigured else {
            isLoading = false
            return
        }
        isLoading = true
        defer { if episodeLoadRequestID == requestID { isLoading = false } }

        let client = TMDBConfiguration.makeClient()
        // Refresh in small batches. The cached queue is already visible, and
        // yielding between batches keeps scrolling and taps responsive even
        // when a library contains dozens of followed series.
        let refreshBatch = Array(needsRefresh.prefix(5))
        for entry in refreshBatch {
            refreshedSeriesIDs.insert(entry.tmdbID)
            guard !Task.isCancelled, episodeLoadRequestID == requestID else { return }
            var existingSnapshots: [(CachedNextEpisode, TVEpisode, Date)] = []
            var previousNextEpisode: (title: String?, code: String?, airDate: String?)?
            var insertedRows: [CachedNextEpisode] = []
            var deletedRows: [CachedNextEpisode] = []
            do {
                let details = try await client.televisionDetails(id: entry.tmdbID)
                guard !Task.isCancelled, episodeLoadRequestID == requestID else { return }
                let existingRows = cacheBySeries[entry.tmdbID] ?? []
                let cachedSeasonNumbers = Set(existingRows.map(\.seasonNumber))
                let latestSeasonNumber = details.regularSeasons.map(\.seasonNumber).max()
                // Older seasons remain local. Refresh only seasons not yet cached
                // plus the newest season, where new episodes are most likely to appear.
                let seasonsToFetch = details.regularSeasons.filter {
                    !cachedSeasonNumbers.contains($0.seasonNumber) || $0.seasonNumber == latestSeasonNumber
                }.sorted { $0.seasonNumber < $1.seasonNumber }
                let seasonResponses = try await withThrowingTaskGroup(of: TVSeasonDetails.self) { group in
                    for season in seasonsToFetch {
                        group.addTask {
                            try await client.televisionSeason(id: entry.tmdbID, seasonNumber: season.seasonNumber)
                        }
                    }
                    var responses: [TVSeasonDetails] = []
                    for try await response in group { responses.append(response) }
                    return responses.sorted { $0.seasonNumber < $1.seasonNumber }
                }
                guard !Task.isCancelled, episodeLoadRequestID == requestID else { return }

                let refreshedEpisodes = seasonResponses.flatMap(\.episodes).filter { $0.seasonNumber > 0 && $0.episodeNumber > 0 }
                let existingByID = Dictionary(existingRows.map { ($0.stableID, $0) }, uniquingKeysWith: { first, _ in first })
                existingSnapshots = existingRows.map { ($0, $0.episode, $0.fetchedAt) }
                previousNextEpisode = (
                    title: entry.nextEpisodeTitle,
                    code: entry.nextEpisodeCode,
                    airDate: entry.nextEpisodeAirDate
                )
                let incomingIDs = Set(refreshedEpisodes.map {
                    EpisodeProgress.makeStableID(seriesID: entry.tmdbID, seasonNumber: $0.seasonNumber, episodeNumber: $0.episodeNumber)
                })

                for episode in refreshedEpisodes {
                    let stableID = EpisodeProgress.makeStableID(seriesID: entry.tmdbID, seasonNumber: episode.seasonNumber, episodeNumber: episode.episodeNumber)
                    if let row = existingByID[stableID] {
                        row.update(with: episode, fetchedAt: now)
                    } else {
                        let row = CachedNextEpisode(seriesID: entry.tmdbID, episode: episode, fetchedAt: now)
                        insertedRows.append(row)
                        modelContext.insert(row)
                    }
                }
                let refreshedSeasonNumbers = Set(seasonsToFetch.map(\.seasonNumber))
                for row in existingRows where refreshedSeasonNumbers.contains(row.seasonNumber) && !incomingIDs.contains(row.stableID) {
                    deletedRows.append(row)
                    modelContext.delete(row)
                }

                if let upcoming = details.nextEpisodeToAir {
                    entry.nextEpisodeTitle = upcoming.name
                    entry.nextEpisodeCode = upcoming.displayCode
                    entry.nextEpisodeAirDate = upcoming.airDate
                } else {
                    entry.nextEpisodeTitle = nil
                    entry.nextEpisodeCode = nil
                    entry.nextEpisodeAirDate = nil
                }
                try modelContext.save()

                let untouchedEpisodes = existingRows
                    .filter { !refreshedSeasonNumbers.contains($0.seasonNumber) }
                    .map(\.episode)
                let refreshed = (untouchedEpisodes + refreshedEpisodes).sorted {
                    if $0.seasonNumber != $1.seasonNumber { return $0.seasonNumber < $1.seasonNumber }
                    return $0.episodeNumber < $1.episodeNumber
                }
                result[entry.tmdbID] = refreshed.first(where: { episode in
                    let key = EpisodeProgress.makeStableID(seriesID: entry.tmdbID, seasonNumber: episode.seasonNumber, episodeNumber: episode.episodeNumber)
                    return !watched.contains(key) && episode.airDate.map { UpcomingDateFormatting.isOnOrBefore($0, today: Self.todayISODate) } == true
                })
            } catch {
                // Undo only this series' cache refresh. Never roll back the shared
                // context, which may contain unrelated user edits.
                for row in insertedRows { modelContext.delete(row) }
                for row in deletedRows { modelContext.insert(row) }
                for (row, episode, fetchedAt) in existingSnapshots {
                    row.update(with: episode, fetchedAt: fetchedAt)
                }
                if let previousNextEpisode {
                    entry.nextEpisodeTitle = previousNextEpisode.title
                    entry.nextEpisodeCode = previousNextEpisode.code
                    entry.nextEpisodeAirDate = previousNextEpisode.airDate
                }

                if !Task.isCancelled, episodeLoadRequestID == requestID {
                    loadError = "Vissa avsnitt kunde inte uppdateras. Sparade avsnitt visas fortfarande."
                }
            }
        }
        guard !Task.isCancelled, episodeLoadRequestID == requestID else { return }
        nextEpisodes = result

        // Continue hydrating the remaining series in the background, five at a
        // time. Checkmark changes and ordinary renders use cache-only mode.
        if refreshRemote && needsRefresh.count > refreshBatch.count {
            Task {
                await Task.yield()
                await loadNextEpisodes()
            }
        }
    }

    @MainActor private func updateReturnWatchIfCaughtUp(entry: LibraryEntry, justWatchedID: String) async {
        guard TMDBConfiguration.isConfigured else { return }
        do {
            let client = TMDBConfiguration.makeClient()
            let details = try await client.televisionDetails(id: entry.tmdbID)
            guard !Task.isCancelled else { return }

            // The Progress cache is populated with every regular season when a
            // series is first hydrated. Reuse those episodes for the caught-up
            // check and request only seasons that are genuinely absent.
            let progressWriter = EpisodeProgressWriter(modelContainer: modelContext.container)
            let cachedEpisodes = try await progressWriter.cachedEpisodes(for: entry.tmdbID)
            let cachedRows = cachedEpisodes.filter { $0.seasonNumber > 0 && $0.episodeNumber > 0 }
            let cachedSeasonNumbers = Set(cachedRows.map(\.seasonNumber))
            let missingSeasons = details.regularSeasons
                .filter { !cachedSeasonNumbers.contains($0.seasonNumber) }
                .sorted { $0.seasonNumber < $1.seasonNumber }

            var airedEpisodes = cachedRows.map(\.episode)
            for startIndex in stride(from: 0, to: missingSeasons.count, by: 4) {
                guard !Task.isCancelled else { return }
                let batch = Array(missingSeasons[startIndex..<min(startIndex + 4, missingSeasons.count)])
                let batchResponses = try await withThrowingTaskGroup(of: TVSeasonDetails.self) { group in
                    for season in batch {
                        group.addTask {
                            try await client.televisionSeason(id: entry.tmdbID, seasonNumber: season.seasonNumber)
                        }
                    }
                    var responses: [TVSeasonDetails] = []
                    for try await response in group { responses.append(response) }
                    return responses
                }
                airedEpisodes.append(contentsOf: batchResponses.flatMap(\.episodes))
            }

            guard !Task.isCancelled else { return }
            let airedEpisodeKeys = Set(airedEpisodes.compactMap { episode -> String? in
                guard episode.episodeNumber > 0,
                      episode.airDate.map({ UpcomingDateFormatting.isOnOrBefore($0, today: Self.todayISODate) }) == true else { return nil }
                return EpisodeProgress.makeStableID(seriesID: entry.tmdbID, seasonNumber: episode.seasonNumber, episodeNumber: episode.episodeNumber)
            })
            let currentWatchedKeys = try await progressWriter.watchedStableIDs(for: entry.tmdbID).union([justWatchedID])
            guard !airedEpisodeKeys.isEmpty, airedEpisodeKeys.isSubset(of: currentWatchedKeys) else { return }
            let previousReturnWatchIDs = returnWatchIDsRaw
            let previousStatus = entry.statusRawValue
            let previousUpdatedAt = entry.dateUpdated
            var ids = Set(returnWatchIDsRaw.split(separator: ",").compactMap { Int($0) })
            ids.insert(entry.tmdbID)
            returnWatchIDsRaw = ids.sorted().map(String.init).joined(separator: ",")
            entry.status = .watched
            do {
                try modelContext.save()
            } catch {
                // Keep the library status and return-watch list in sync if persistence fails.
                returnWatchIDsRaw = previousReturnWatchIDs
                entry.statusRawValue = previousStatus
                entry.dateUpdated = previousUpdatedAt
                loadError = error.localizedDescription
                throw error
            }
        } catch {
            if loadError == nil {
                loadError = "Seriens återkomstbevakning kunde inte uppdateras just nu."
            }
        }
    }
    private static var todayISODate: String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = .current; formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: .now)
    }

    private func markMovieWatched(_ entry: LibraryEntry) {
        let previousStatus = entry.statusRawValue
        let previousUpdatedAt = entry.dateUpdated
        let event = MovieWatchEvent(
            tmdbID: entry.tmdbID,
            title: entry.title,
            posterPath: entry.posterPath
        )

        // Marking a movie from the progress queue must create the same
        // immutable viewing event as marking it from its detail page.
        modelContext.insert(event)
        entry.status = .watched

        do {
            try modelContext.save()
            loadError = nil
            synchronizeNotificationsAfterLibraryChange()
        } catch {
            let saveError = error.localizedDescription
            modelContext.delete(event)
            entry.statusRawValue = previousStatus
            entry.dateUpdated = previousUpdatedAt
            loadError = saveError
        }
    }

    private func synchronizeNotificationsAfterLibraryChange() {
        Task { @MainActor in
            do {
                _ = try await WatchlistNotificationService.synchronize(in: modelContext, force: true)
            } catch {
                // A failed refresh is retried on the next app activation.
            }
        }
    }

    private func markWatched(entry: LibraryEntry, episode: TVEpisode) {
        let seriesID = entry.tmdbID
        let key = EpisodeProgress.makeStableID(
            seriesID: seriesID,
            seasonNumber: episode.seasonNumber,
            episodeNumber: episode.episodeNumber
        )
        let container = modelContext.container

        // Optimistically remove the completed episode from the visible queue.
        // Persist on the dedicated model actor so a SwiftData fetch/save cannot
        // block scrolling or touch handling on the main actor.
        nextEpisodes[seriesID] = nil

        Task {
            do {
                let writer = EpisodeProgressWriter(modelContainer: container)
                try await writer.setWatched(true, seriesID: seriesID, episode: episode)

                await MainActor.run {
                    // Advance only this series from its already-loaded episode cache.
                    // A watched tap must not rebuild and sort the entire Progress queue.
                    let watchedKeys = Set(watchedProgress.map(\.stableID)).union([key])
                    let nextCachedEpisode = cachedNextEpisodes
                        .lazy
                        .filter { row in
                            guard row.seriesID == seriesID,
                                  row.episodeNumber > 0,
                                  let airDate = row.airDate,
                                  UpcomingDateFormatting.isOnOrBefore(airDate, today: Self.todayISODate)
                            else { return false }
                            return !watchedKeys.contains(row.stableID)
                        }
                        .min {
                            if $0.seasonNumber != $1.seasonNumber { return $0.seasonNumber < $1.seasonNumber }
                            return $0.episodeNumber < $1.episodeNumber
                        }
                    nextEpisodes[seriesID] = nextCachedEpisode?.episode
                    // Promote this series as soon as its next released episode
                    // is available, independent of its library update timestamp.
                    recentlyAdvancedSeriesIDs.removeAll { $0 == seriesID }
                    if nextCachedEpisode != nil {
                        recentlyAdvancedSeriesIDs.insert(seriesID, at: 0)
                    }

                    // Let SwiftUI render the immediate queue update before the
                    // full return-watch metadata check for a completed run.
                    if nextCachedEpisode == nil {
                        Task {
                            await Task.yield()
                            await updateReturnWatchIfCaughtUp(entry: entry, justWatchedID: key)
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    loadError = "Avsnittet kunde inte markeras som sett: \(error.localizedDescription)"
                    Task { await loadNextEpisodes() }
                }
            }
        }
    }
}
