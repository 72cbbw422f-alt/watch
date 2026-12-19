import SwiftUI
import SwiftData
import NukeUI
import Nuke

enum UpcomingDateFormatting {
    static func todayISODate(for date: Date = .now, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// TMDB provides date-only values. Parse and format in UTC so a local
    /// timezone offset can never move a premiere to the previous/next day.
    static func displayDate(from isoDate: String) -> String? {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.calendar = Calendar(identifier: .gregorian)
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.dateFormat = "yyyy-MM-dd"
        parser.isLenient = false

        guard let date = parser.date(from: isoDate),
              parser.string(from: date) == isoDate else { return nil }

        let display = DateFormatter()
        display.locale = Locale(identifier: "sv_SE")
        display.calendar = Calendar(identifier: .gregorian)
        display.timeZone = TimeZone(secondsFromGMT: 0)
        display.dateFormat = "EEEE d MMMM"
        return display.string(from: date)
    }

    /// Compares date-only ISO values after strict validation. The caller supplies
    /// today's date in the user's local calendar, avoiding UTC/local-day drift.
    static func isOnOrAfter(_ isoDate: String, today: String) -> Bool {
        guard isValidISODate(isoDate), isValidISODate(today) else { return false }
        return isoDate >= today
    }

    static func isOnOrBefore(_ isoDate: String, today: String) -> Bool {
        guard isValidISODate(isoDate), isValidISODate(today) else { return false }
        return isoDate <= today
    }

    /// Validates the fixed-width Gregorian date directly from UTF-8 storage,
    /// avoiding formatter and temporary-array allocations in episode filters.
    static func isValidISODate(_ isoDate: String) -> Bool {
        let bytes = isoDate.utf8
        guard bytes.count == 10 else { return false }

        let start = bytes.startIndex
        let yearSeparator = bytes.index(start, offsetBy: 4)
        let monthSeparator = bytes.index(start, offsetBy: 7)
        guard bytes[yearSeparator] == 45,
              bytes[monthSeparator] == 45 else { return false }

        func number(from offset: Int, count: Int) -> Int? {
            var value = 0
            var index = bytes.index(start, offsetBy: offset)
            for _ in 0..<count {
                let digit = bytes[index]
                guard digit >= 48, digit <= 57 else { return nil }
                value = value * 10 + Int(digit - 48)
                index = bytes.index(after: index)
            }
            return value
        }

        guard let year = number(from: 0, count: 4),
              let month = number(from: 5, count: 2),
              let day = number(from: 8, count: 2),
              year > 0,
              (1...12).contains(month),
              day > 0 else { return false }

        let isLeapYear = year.isMultiple(of: 4)
            && (!year.isMultiple(of: 100) || year.isMultiple(of: 400))
        let daysInMonth: Int
        switch month {
        case 2: daysInMonth = isLeapYear ? 29 : 28
        case 4, 6, 9, 11: daysInMonth = 30
        default: daysInMonth = 31
        }
        return day <= daysInMonth
    }
}

enum UpcomingSeriesSelection {
    static func shouldRefreshReturnWatch(
        lastCheckedAt: TimeInterval?,
        now: Date = .now
    ) -> Bool {
        guard let lastCheckedAt else { return true }
        return now.timeIntervalSince1970 - lastCheckedAt >= 24 * 60 * 60
    }

    /// A manually selected library status takes precedence over automatic
    /// return-watch reactivation. Only completed series may be reactivated.
    static func shouldReactivateReturnWatch(status: LibraryStatus) -> Bool {
        status == .watched
    }

    static func shouldShowDatedEpisode(
        status: LibraryStatus,
        tmdbID: Int,
        returnWatchIDs: Set<Int>
    ) -> Bool {
        guard !returnWatchIDs.contains(tmdbID) else { return false }
        return status == .monitoring || status == .watching
    }

    static func highestWatchedSeason(
        progressSeasonNumbers: [Int],
        historySeasonNumbers: [Int]
    ) -> Int {
        (progressSeasonNumbers + historySeasonNumbers).max() ?? 0
    }

    static func announcedSeasonToReactivate(
        in seasons: [TVSeason],
        highestWatchedSeason: Int
    ) -> TVSeason? {
        seasons
            .filter { season in
                season.seasonNumber > highestWatchedSeason
                    && season.airDate.map(UpcomingDateFormatting.isValidISODate) == true
            }
            .sorted { $0.seasonNumber < $1.seasonNumber }
            .first
    }

    /// A season with an announced date but no episode count stays upcoming.
    /// Once a season with episodes has premiered, return it to active watching.
    static func reactivatedStatus(for season: TVSeason, todayISODate: String) -> LibraryStatus {
        guard season.episodeCount > 0,
              let airDate = season.airDate,
              UpcomingDateFormatting.isOnOrBefore(airDate, today: todayISODate) else {
            return .monitoring
        }
        return .watching
    }
}

/// A dedicated home for upcoming episodes, premieres and series return tracking.
struct UpcomingView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \LibraryEntry.dateUpdated, order: .reverse) private var entries: [LibraryEntry]
    @AppStorage("watchlist.returnWatch.ids") private var returnWatchIDsRaw = ""
    @AppStorage("watchlist.returnWatch.lastCheck") private var returnWatchLastCheckRaw = ""
    @Query(filter: #Predicate<EpisodeProgress> { $0.isWatched }) private var watchedProgress: [EpisodeProgress]
    @Query private var episodeWatchHistory: [EpisodeWatchEvent]
    @Query private var cachedEpisodes: [CachedNextEpisode]
    @State private var searchText = ""
    @State private var selectedSegment = 0

    private var returnWatchIDs: Set<Int> {
        Set(returnWatchIDsRaw.split(separator: ",").compactMap { Int($0) })
    }

    private var series: [LibraryEntry] {
        entries.filter { MediaKind.isTelevisionStorageValue($0.mediaKind) }
    }

    @State private var returningSeriesSnapshot: [LibraryEntry] = []
    @State private var upcomingMoviesSnapshot: [LibraryEntry] = []
    @State private var datedEpisodesSnapshot: [LibraryEntry] = []

    private var returningSeries: [LibraryEntry] { returningSeriesSnapshot }
    private var upcomingMovies: [LibraryEntry] { upcomingMoviesSnapshot }
    private var datedEpisodes: [LibraryEntry] { datedEpisodesSnapshot }

    private var snapshotSeedKey: String {
        let latestUpdate = entries.first?.dateUpdated.timeIntervalSince1970 ?? 0
        return "\(entries.count)|\(latestUpdate)|\(searchText)|\(returnWatchIDsRaw)|\(Self.todayISODate)"
    }

    private func rebuildUpcomingSnapshot() {
        let startedAt = ProcessInfo.processInfo.systemUptime
        let ids = returnWatchIDs
        let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let today = Self.todayISODate
        let televisionEntries = entries.filter {
            MediaKind.isTelevisionStorageValue($0.mediaKind)
        }

        datedEpisodesSnapshot = televisionEntries.filter { entry in
            guard UpcomingSeriesSelection.shouldShowDatedEpisode(
                status: entry.status,
                tmdbID: entry.tmdbID,
                returnWatchIDs: ids
            ), let date = entry.nextEpisodeAirDate,
               UpcomingDateFormatting.isOnOrAfter(date, today: today) else { return false }
            return term.isEmpty || entry.title.localizedCaseInsensitiveContains(term)
        }.sorted {
            let lhsDate = $0.nextEpisodeAirDate ?? "9999-12-31"
            let rhsDate = $1.nextEpisodeAirDate ?? "9999-12-31"
            if lhsDate != rhsDate { return lhsDate < rhsDate }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }

        returningSeriesSnapshot = televisionEntries.filter {
            ids.contains($0.tmdbID)
                && (term.isEmpty || $0.title.localizedCaseInsensitiveContains(term))
        }.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }

        upcomingMoviesSnapshot = entries.filter { entry in
            guard entry.mediaKind == "movie", entry.status == .wantToWatch,
                  let date = entry.releaseDate,
                  UpcomingDateFormatting.isOnOrAfter(date, today: today) else { return false }
            return term.isEmpty || entry.title.localizedCaseInsensitiveContains(term)
        }.sorted {
            let lhsDate = $0.releaseDate ?? "9999-12-31"
            let rhsDate = $1.releaseDate ?? "9999-12-31"
            if lhsDate != rhsDate { return lhsDate < rhsDate }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }

        WatchlistPerformanceLog.measure(
            "upcoming.snapshot.rebuilt entries=\(entries.count) episodes=\(datedEpisodesSnapshot.count) returning=\(returningSeriesSnapshot.count) movies=\(upcomingMoviesSnapshot.count)",
            since: startedAt
        )
    }

    private static var todayISODate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: .now)
    }

    private func formattedDateOrFallback(_ isoDate: String?) -> String {
        guard let isoDate, !isoDate.isEmpty else { return "Datum saknas" }
        return UpcomingDateFormatting.displayDate(from: isoDate) ?? "Ogiltigt datum"
    }

    private func returnWatchDateLabel(for entry: LibraryEntry) -> String {
        guard let date = entry.nextEpisodeAirDate, !date.isEmpty else {
            return "Premiärdatum saknas"
        }
        let isFutureDate = UpcomingDateFormatting.isOnOrAfter(date, today: Self.todayISODate)
        let prefix = isFutureDate ? "Nästa avsnitt" : "Senast kända avsnitt"
        let displayDate = formattedDateOrFallback(date)
        if let code = entry.nextEpisodeCode, !code.isEmpty {
            return "\(prefix) · \(code) · \(displayDate)"
        }
        return "\(prefix) · \(displayDate)"
    }

    private var datedEpisodes: [LibraryEntry] {
        let ids = returnWatchIDs
        let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return series.filter { entry in
            guard UpcomingSeriesSelection.shouldShowDatedEpisode(
                status: entry.status,
                tmdbID: entry.tmdbID,
                returnWatchIDs: ids
            ), let date = entry.nextEpisodeAirDate,
               UpcomingDateFormatting.isOnOrAfter(date, today: Self.todayISODate) else { return false }
            return term.isEmpty || entry.title.localizedCaseInsensitiveContains(term)
        }.sorted {
            let lhsDate = $0.nextEpisodeAirDate ?? "9999-12-31"
            let rhsDate = $1.nextEpisodeAirDate ?? "9999-12-31"
            if lhsDate != rhsDate { return lhsDate < rhsDate }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 22) {
                    header
                    HStack(spacing: 8) {
                        segment("Serier", value: 0, count: datedEpisodes.count + returningSeries.count)
                        segment("Filmer", value: 1, count: upcomingMovies.count)
                    }
                    .padding(.horizontal, 20)

                    if selectedSegment == 0 {
                        sectionHeader("AVSNITT OCH PREMIÄRER", count: datedEpisodes.count)
                        if datedEpisodes.isEmpty {
                            emptySection("Inga kommande avsnitt med känt datum", symbol: "calendar")
                        } else {
                            LazyVStack(spacing: 14) {
                                ForEach(datedEpisodes) { entry in
                                    NavigationLink { MediaDetailView(item: entry.mediaItem) } label: {
                                        upcomingRow(entry, subtitle: entry.nextEpisodeCode ?? "Kommande avsnitt", detail: formattedDateOrFallback(entry.nextEpisodeAirDate))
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
                                    NavigationLink { MediaDetailView(item: entry.mediaItem) } label: {
                                        upcomingRow(entry, subtitle: "Bevakar seriens återkomst", detail: returnWatchDateLabel(for: entry))
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    } else {
                        sectionHeader("FILMPREMIÄRER", count: upcomingMovies.count)
                        if upcomingMovies.isEmpty {
                            emptySection("Inga kommande filmpremiärer i din lista", symbol: "film")
                        } else {
                            LazyVStack(spacing: 14) {
                                ForEach(upcomingMovies) { entry in
                                    NavigationLink { MediaDetailView(item: entry.mediaItem) } label: {
                                        upcomingRow(entry, subtitle: "Film · premiär", detail: formattedDateOrFallback(entry.releaseDate))
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 48)
            }
        }
        .searchable(text: $searchText, prompt: selectedSegment == 0 ? "Sök bland kommande serier" : "Sök bland filmpremiärer")
        .navigationDestination(for: MediaItem.self) { MediaDetailView(item: $0) }
        .toolbar(.hidden, for: .navigationBar)
        .task(id: snapshotSeedKey) {
            rebuildUpcomingSnapshot()
        }
        .task {
            // The local Upcoming list is useful immediately. Rechecking followed
            // series is background maintenance and can issue one TMDB request
            // per series, so keep it out of the first navigation window.
            do {
                try await Task.sleep(for: .seconds(5))
                try Task.checkCancellation()
                WatchlistPerformanceLog.mark("upcoming.return_watch_refresh.deferred_start")
                await refreshReturningSeriesIfNeeded()
            } catch {
                // Leaving the tab cancels maintenance that has not started.
            }
        }
    }


    /// Rechecks only completed series that the user explicitly chose to follow
    /// after finishing. A per-series 24-hour cooldown avoids a TMDB request on
    /// every visit while still discovering newly announced seasons automatically.
    @MainActor
    private func refreshReturningSeriesIfNeeded() async {
        guard TMDBConfiguration.isConfigured else { return }
        let ids = returnWatchIDs
        guard !ids.isEmpty else { return }

        let now = Date.now
        let originalLastCheckRaw = returnWatchLastCheckRaw
        var lastChecks = Dictionary(
            returnWatchLastCheckRaw
                .split(separator: ",")
                .compactMap { pair -> (Int, TimeInterval)? in
                    let parts = pair.split(separator: ":", maxSplits: 1)
                    guard parts.count == 2,
                          let id = Int(parts[0]),
                          let timestamp = TimeInterval(parts[1]) else { return nil }
                    return (id, timestamp)
                },
            uniquingKeysWith: { first, second in max(first, second) }
        )
        let dueIDs = ids.filter { id in
            UpcomingSeriesSelection.shouldRefreshReturnWatch(
                lastCheckedAt: lastChecks[id],
                now: now
            )
        }
        guard !dueIDs.isEmpty else { return }

        let refreshStart = ProcessInfo.processInfo.systemUptime
        let dueIDSet = Set(dueIDs)
        let client = TMDBConfiguration.makeClient()
        var reactivatedIDs = Set<Int>()
        let watchedBySeries = Dictionary(grouping: watchedProgress, by: \.seriesID)
        let historyBySeries = Dictionary(grouping: episodeWatchHistory, by: \.seriesID)
        let affectedEntries = entries.filter {
            dueIDSet.contains($0.tmdbID) && MediaKind.isTelevisionStorageValue($0.mediaKind)
        }
        let entriesBySeriesID = Dictionary(
            affectedEntries.map { ($0.tmdbID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        WatchlistPerformanceLog.mark(
            "upcoming.return_watch_refresh.begin tracked=\(ids.count) due=\(dueIDs.count) affectedEntries=\(affectedEntries.count)"
        )
        let entrySnapshots = affectedEntries.map {
            (entry: $0, status: $0.statusRawValue, updatedAt: $0.dateUpdated,
             title: $0.nextEpisodeTitle, code: $0.nextEpisodeCode,
             airDate: $0.nextEpisodeAirDate)
        }
        let cacheSnapshots = cachedEpisodes
            .filter { dueIDs.contains($0.seriesID) }
            .map { (episode: $0, fetchedAt: $0.fetchedAt) }

        func restorePendingChanges() {
            for snapshot in entrySnapshots {
                snapshot.entry.statusRawValue = snapshot.status
                snapshot.entry.dateUpdated = snapshot.updatedAt
                snapshot.entry.nextEpisodeTitle = snapshot.title
                snapshot.entry.nextEpisodeCode = snapshot.code
                snapshot.entry.nextEpisodeAirDate = snapshot.airDate
            }
            for snapshot in cacheSnapshots {
                snapshot.episode.fetchedAt = snapshot.fetchedAt
            }
        }

        for id in dueIDs.sorted() {
            guard !Task.isCancelled else {
                restorePendingChanges()
                return
            }
            guard let entry = entriesBySeriesID[id],
                  UpcomingSeriesSelection.shouldReactivateReturnWatch(status: entry.status) else {
                continue
            }

            do {
                let details = try await client.televisionDetails(id: id)
                // Only start the 24-hour cooldown after TMDB returned usable details.
                // A transient failure must be retried on the next visit.
                lastChecks[id] = now.timeIntervalSince1970
                let highestWatchedSeason = UpcomingSeriesSelection.highestWatchedSeason(
                    progressSeasonNumbers: (watchedBySeries[id] ?? []).map(\.seasonNumber),
                    historySeasonNumbers: (historyBySeries[id] ?? []).map(\.seasonNumber)
                )

                if let next = details.nextEpisodeToAir,
                   let date = next.airDate,
                   UpcomingDateFormatting.isValidISODate(date),
                   date >= Self.todayISODate {
                    entry.nextEpisodeTitle = next.name
                    entry.nextEpisodeCode = next.displayCode
                    entry.nextEpisodeAirDate = date
                    entry.status = .monitoring
                    reactivatedIDs.insert(id)
                    continue
                }

                // TMDB can announce a season before its first episode has a
                // next_episode_to_air record. Use the season premiere date as
                // the fallback signal, but only for a season beyond the user's
                // highest watched season.
                if let announcedSeason = UpcomingSeriesSelection.announcedSeasonToReactivate(
                    in: details.regularSeasons,
                    highestWatchedSeason: highestWatchedSeason
                ), let date = announcedSeason.airDate {
                    entry.nextEpisodeTitle = announcedSeason.displayName
                    entry.nextEpisodeCode = String(format: "S%02d", announcedSeason.seasonNumber)
                    entry.nextEpisodeAirDate = date
                    let reactivatedStatus = UpcomingSeriesSelection.reactivatedStatus(
                        for: announcedSeason,
                        todayISODate: Self.todayISODate
                    )
                    entry.status = reactivatedStatus
                    if reactivatedStatus == .watching {
                        // Force the Progress cache to refresh immediately so an
                        // already-released season appears without waiting 12 hours.
                        for cached in cachedEpisodes where cached.seriesID == id {
                            cached.fetchedAt = .distantPast
                        }
                    }
                    reactivatedIDs.insert(id)
                } else {
                    // A previous date may have become stale after a season was
                    // postponed or removed from TMDB. Keep it in return tracking.
                    entry.nextEpisodeTitle = nil
                    entry.nextEpisodeCode = nil
                    entry.nextEpisodeAirDate = nil
                }
            } catch is CancellationError {
                restorePendingChanges()
                return
            } catch {
                // A failed lookup must not remove a title from return tracking.
                continue
            }
        }

        // Cancellation can arrive during the final network request, where there
        // is no next loop iteration to hit the guard at the top.
        guard !Task.isCancelled else {
            restorePendingChanges()
            return
        }

        WatchlistPerformanceLog.measure(
            "upcoming.return_watch_refresh.requests_complete due=\(dueIDs.count) reactivated=\(reactivatedIDs.count)",
            since: refreshStart
        )
        if !reactivatedIDs.isEmpty {
            let remainingIDs = ids.subtracting(reactivatedIDs)
            returnWatchIDsRaw = remainingIDs.sorted().map(String.init).joined(separator: ",")
        }
        returnWatchLastCheckRaw = lastChecks.keys.sorted().compactMap { id in
            lastChecks[id].map { "\(id):\($0)" }
        }.joined(separator: ",")
        do {
            try modelContext.save()
        } catch {
            // Restore every SwiftData field changed by this refresh as well as
            // the UserDefaults tracking state. A later unrelated save must not
            // accidentally commit a refresh whose own save failed.
            restorePendingChanges()
            returnWatchIDsRaw = ids.sorted().map(String.init).joined(separator: ",")
            returnWatchLastCheckRaw = originalLastCheckRaw
        }
    }

    private func segment(_ title: String, value: Int, count: Int) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                selectedSegment = value
                searchText = ""
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                Text(String(count))
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .opacity(selectedSegment == value ? 0.9 : 0.65)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(selectedSegment == value ? WatchlistColor.accent : WatchlistColor.secondaryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(selectedSegment == value ? WatchlistColor.accent.opacity(0.12) : WatchlistColor.surface, in: Capsule())
            .overlay(Capsule().stroke(selectedSegment == value ? WatchlistColor.accent.opacity(0.65) : WatchlistColor.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("HÅLL KOLL PÅ FRAMTIDEN").font(.system(size: 9, weight: .bold)).tracking(2).foregroundStyle(WatchlistColor.accent)
            Text("Kommande").font(.system(size: 34, weight: .bold, design: .rounded)).tracking(-1).foregroundStyle(WatchlistColor.primaryText)
            Text("Nya avsnitt, premiärer och seriernas återkomst.").font(.system(size: 12)).foregroundStyle(WatchlistColor.secondaryText)
            HStack(spacing: 7) {
                Label("\(datedEpisodes.count + upcomingMovies.count) datum", systemImage: "calendar")
                Text("·")
                Label("\(returningSeries.count) bevakningar", systemImage: "bell.badge")
            }
            .font(.system(size: 10, weight: .semibold)).foregroundStyle(WatchlistColor.accent)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(WatchlistColor.accent.opacity(0.10), in: Capsule())
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [WatchlistColor.surfaceElevated, WatchlistColor.surface, WatchlistColor.background], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 72, weight: .ultraLight))
                        .foregroundStyle(WatchlistColor.accent.opacity(0.12))
                        .rotationEffect(.degrees(-9)).offset(x: -8, y: 8)
                }
        }
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(WatchlistColor.hairline.opacity(0.7), lineWidth: 1))
        .shadow(color: WatchlistColor.accent.opacity(0.07), radius: 20, y: 8)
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
            ZStack(alignment: .bottomLeading) {
                Group {
                    if let url = entry.mediaItem.posterURL {
                        LazyImage(url: url) { state in
                            if let image = state.image {
                                image.resizable().scaledToFill()
                            } else if state.error != nil {
                                posterFailurePlaceholder
                            } else {
                                posterPlaceholder
                            }
                        }
                        .processors([ImageProcessors.Resize(size: CGSize(width: 216, height: 312), contentMode: .aspectFill)])
                        .onDisappear(.lowerPriority)
                    } else { posterPlaceholder }
                }
                .frame(width: 72, height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                    .frame(width: 72, height: 104).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Image(systemName: "calendar")
                    .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                    .padding(6).background(WatchlistColor.accent, in: Circle()).padding(6)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.title).font(.system(size: 14, weight: .bold)).foregroundStyle(WatchlistColor.primaryText).lineLimit(2)
                Text(subtitle).font(.system(size: 10, weight: .bold)).foregroundStyle(WatchlistColor.accent)
                Text(detail).font(.system(size: 10)).foregroundStyle(WatchlistColor.secondaryText)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(WatchlistColor.mutedText)
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [WatchlistColor.surfaceElevated, WatchlistColor.surface], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(WatchlistColor.hairline.opacity(0.75), lineWidth: 1))
        .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
    }

    private var posterPlaceholder: some View {
        RoundedRectangle(cornerRadius: 9).fill(WatchlistColor.surfaceElevated)
            .overlay(Image(systemName: "tv").foregroundStyle(WatchlistColor.mutedText))
    }

    private var posterFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay(Image(systemName: "photo.badge.exclamationmark").foregroundStyle(WatchlistColor.mutedText))
    }

    private func emptySection(_ message: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(WatchlistColor.mutedText)
            Text(message).font(.system(size: 11)).foregroundStyle(WatchlistColor.secondaryText)
            Spacer(minLength: 0)
        }.padding(14).background(WatchlistColor.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
    }
}
