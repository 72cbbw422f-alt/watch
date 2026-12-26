import SwiftUI
import SwiftData

private struct ViewingHistoryRow: Identifiable {
    let id: String
    let date: Date
    let title: String
    let detail: String
    let symbol: String
    let source: String
    let episodeEvent: EpisodeWatchEvent?
    let movieEvent: MovieWatchEvent?
}

private struct ViewingHistorySection: Identifiable {
    let date: Date
    let rows: [ViewingHistoryRow]
    var id: Date { date }
}

struct EpisodeHistoryView: View {
    @Query(sort: \EpisodeWatchEvent.watchedAt, order: .reverse)
    private var events: [EpisodeWatchEvent]
    @Query(sort: \MovieWatchEvent.watchedAt, order: .reverse)
    private var movieEvents: [MovieWatchEvent]
    @Query private var entries: [LibraryEntry]
    @Environment(\.modelContext) private var modelContext
    @State private var pendingDeletion: ViewingHistoryRow?
    @State private var pendingRewatchCleanup: ViewingHistoryRow?
    @State private var historyError: String?
    @State private var visibleHistoryLimit = 100
    @State private var episodeRewatchCounts: [String: Int] = [:]
    @State private var movieRewatchCounts: [Int: Int] = [:]
    @State private var cachedSeriesNames: [Int: String] = [:]

    // Rebuild expensive summaries only when the underlying records change.
    private var historySnapshotIdentity: Int {
        var hasher = Hasher()
        for event in events {
            hasher.combine(event.id)
            hasher.combine(event.watchedAt)
            hasher.combine(event.seriesID)
            hasher.combine(event.seasonNumber)
            hasher.combine(event.episodeNumber)
            hasher.combine(event.episodeTitle)
            hasher.combine(event.sourceRawValue)
        }
        for event in movieEvents {
            hasher.combine(event.id)
            hasher.combine(event.watchedAt)
            hasher.combine(event.tmdbID)
            hasher.combine(event.title)
            hasher.combine(event.sourceRawValue)
        }
        for entry in entries {
            hasher.combine(entry.tmdbID)
            hasher.combine(entry.title)
            hasher.combine(entry.mediaKind)
        }
        return hasher.finalize()
    }

    private func refreshHistorySnapshot() {
        episodeRewatchCounts = WatchStatisticsCalculator.countsByIdentity(
            events: events,
            identity: \.episodeStableID
        ).mapValues { max($0 - 1, 0) }
        movieRewatchCounts = WatchStatisticsCalculator.countsByIdentity(
            events: movieEvents,
            identity: \.tmdbID
        ).mapValues { max($0 - 1, 0) }
        cachedSeriesNames = seriesNames
    }

    init() {
        // History only needs series titles. Avoid loading every movie in a large
        // library just to build the episode-name lookup table.
        _entries = Query(filter: #Predicate<LibraryEntry> {
            $0.mediaKind == "tv" || $0.mediaKind == "television"
        })
    }

    private var seriesNames: [Int: String] {
        Dictionary(entries.map {
            ($0.tmdbID, $0.title)
        }, uniquingKeysWith: { first, _ in first })
    }

    // The @Query collections are already sorted newest-first. Merge only the
    // requested page instead of materializing and sorting the entire history
    // every time SwiftUI evaluates this screen.
    private func makeHistoryRows(limit: Int) -> [ViewingHistoryRow] {
        let names = cachedSeriesNames
        var rows: [ViewingHistoryRow] = []
        rows.reserveCapacity(min(limit, events.count + movieEvents.count))
        var episodeIndex = 0
        var movieIndex = 0

        while rows.count < limit && (episodeIndex < events.count || movieIndex < movieEvents.count) {
            let useEpisode = movieIndex >= movieEvents.count ||
                (episodeIndex < events.count && events[episodeIndex].watchedAt >= movieEvents[movieIndex].watchedAt)

            if useEpisode {
                let event = events[episodeIndex]
                episodeIndex += 1
                rows.append(ViewingHistoryRow(
                    id: "episode-\(event.id.uuidString)",
                    date: event.watchedAt,
                    title: names[event.seriesID] ?? "TV Show",
                    detail: "S\(String(format: "%02d", event.seasonNumber))E\(String(format: "%02d", event.episodeNumber)) · \(event.episodeTitle)",
                    symbol: "tv",
                    source: event.sourceRawValue,
                    episodeEvent: event,
                    movieEvent: nil
                ))
            } else {
                let event = movieEvents[movieIndex]
                movieIndex += 1
                rows.append(ViewingHistoryRow(
                    id: "movie-\(event.id.uuidString)",
                    date: event.watchedAt,
                    title: event.title,
                    detail: "Film",
                    symbol: "film",
                    source: event.sourceRawValue,
                    episodeEvent: nil,
                    movieEvent: event
                ))
            }
        }
        return rows
    }

    private func makeHistorySections(from rows: [ViewingHistoryRow]) -> [ViewingHistorySection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: rows) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in
            ViewingHistorySection(date: day, rows: grouped[day] ?? [])
        }
    }

    private func sectionTitle(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "TODAY" }
        if calendar.isDateInYesterday(date) { return "YESTERDAY" }
        return date.formatted(.dateTime.locale(Locale(identifier: "en_US")).weekday(.wide).day().month(.wide).year()).uppercased()
    }

    var body: some View {
        let rows = makeHistoryRows(limit: visibleHistoryLimit)
        let sections = makeHistorySections(from: rows)
        let hasMoreHistory = rows.count < events.count + movieEvents.count

        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            if events.isEmpty && movieEvents.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(sections) { section in
                        Section(sectionTitle(for: section.date)) {
                            ForEach(section.rows) { row in
                                HStack(spacing: 12) {
                                    Image(systemName: row.symbol)
                                        .foregroundStyle(WatchlistColor.accent)
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(row.title)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(WatchlistColor.primaryText)
                                        Text(row.detail)
                                            .font(.system(size: 11))
                                            .foregroundStyle(WatchlistColor.secondaryText)
                                            .lineLimit(2)
                                        Text(row.date.formatted(date: .omitted, time: .shortened))
                                            .font(.system(size: 10))
                                            .foregroundStyle(WatchlistColor.mutedText)
                                    }
                                    Spacer()
                                    Text(row.source == "manual" ? "MANUAL" : row.source.uppercased())
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(WatchlistColor.accent)
                                }
                                .padding(.vertical, 6)
                                .listRowBackground(WatchlistColor.surface)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        pendingDeletion = row
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                                .contextMenu {
                                    Button(role: .destructive) {
                                        pendingDeletion = row
                                    } label: {
                                        Label("Delete Viewing", systemImage: "trash")
                                    }
                                    let additionalCount = additionalViewingCount(
                                        for: row,
                                        episodeCounts: episodeRewatchCounts,
                                        movieCounts: movieRewatchCounts
                                    )
                                    if additionalCount > 0 {
                                        Button(role: .destructive) {
                                            pendingRewatchCleanup = row
                                        } label: {
                                            Label("Clear Rewatches (\(additionalCount))", systemImage: "arrow.uturn.backward")
                                        }
                                    }
                                }
                                .onAppear {
                                    if row.id == rows.last?.id && hasMoreHistory {
                                        visibleHistoryLimit += 100
                                    }
                                }
                            }
                        }
                    }
                    if hasMoreHistory {
                        HStack {
                            Spacer()
                            ProgressView("Loading more viewings…")
                                .font(.system(size: 11))
                            Spacer()
                        }
                        .listRowBackground(WatchlistColor.background)
                    }
                }
                .scrollContentBackground(.hidden)
                .listStyle(.plain)
            }
        }
        .task(id: historySnapshotIdentity) {
            refreshHistorySnapshot()
        }
        .navigationTitle("Viewing History")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .confirmationDialog(
            "Delete Viewing Session?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Viewing", role: .destructive) {
                deletePendingViewing()
            }
            Button("Cancel", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            Text("Only the selected viewing session will be deleted. Other history and the title’s watched status will remain unchanged.")
        }
        .confirmationDialog(
            "Rensa omtittningar?",
            isPresented: Binding(
                get: { pendingRewatchCleanup != nil },
                set: { if !$0 { pendingRewatchCleanup = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Clear Rewatches", role: .destructive) {
                clearAdditionalViewings()
            }
            Button("Cancel", role: .cancel) {
                pendingRewatchCleanup = nil
            }
        } message: {
            Text("All additional viewing sessions for this movie or episode will be deleted. The first recorded viewing and the title’s watched status will be kept.")
        }
        .alert("Couldn’t Update History", isPresented: Binding(
            get: { historyError != nil },
            set: { if !$0 { historyError = nil } }
        )) {
            Button("OK", role: .cancel) { historyError = nil }
        } message: {
            Text(historyError ?? "An unexpected error occurred.")
        }
    }

    private func additionalViewingCount(
        for row: ViewingHistoryRow,
        episodeCounts: [String: Int],
        movieCounts: [Int: Int]
    ) -> Int {
        if let event = row.movieEvent {
            return movieCounts[event.tmdbID, default: 0]
        }
        if let event = row.episodeEvent {
            return episodeCounts[event.episodeStableID, default: 0]
        }
        return 0
    }

    private func clearAdditionalViewings() {
        guard let row = pendingRewatchCleanup else { return }
        pendingRewatchCleanup = nil

        var deletedEvents: [MovieWatchEvent] = []
        var deletedEpisodes: [EpisodeWatchEvent] = []
        if let event = row.movieEvent {
            let matching = movieEvents.filter { $0.tmdbID == event.tmdbID }
            let extras = WatchHistoryCleanup.additionalEventsToDelete(
                from: matching,
                watchedAt: { $0.watchedAt },
                identity: { $0.id.uuidString }
            )
            deletedEvents = extras
            for extraViewing in extras {
                modelContext.delete(extraViewing)
            }
        } else if let event = row.episodeEvent {
            let matching = events.filter { $0.episodeStableID == event.episodeStableID }
            let extras = WatchHistoryCleanup.additionalEventsToDelete(
                from: matching,
                watchedAt: { $0.watchedAt },
                identity: { $0.id.uuidString }
            )
            deletedEpisodes = extras
            for extraViewing in extras {
                modelContext.delete(extraViewing)
            }
        } else {
            return
        }

        guard !deletedEvents.isEmpty || !deletedEpisodes.isEmpty else { return }
        do {
            try modelContext.save()
        } catch {
            let saveError = error.localizedDescription
            // Restore only the history rows changed by this action. A context-wide
            // rollback could discard unrelated edits elsewhere in the app.
            deletedEvents.forEach { modelContext.insert($0) }
            deletedEpisodes.forEach { modelContext.insert($0) }
            historyError = saveError
        }
    }

    private func deletePendingViewing() {
        guard let row = pendingDeletion else { return }
        pendingDeletion = nil
        let deletedEpisode = row.episodeEvent
        let deletedMovie = row.movieEvent
        guard deletedEpisode != nil || deletedMovie != nil else { return }
        if let deletedEpisode { modelContext.delete(deletedEpisode) }
        if let deletedMovie { modelContext.delete(deletedMovie) }
        do {
            try modelContext.save()
            historyError = nil
        } catch {
            let saveError = error.localizedDescription
            if let deletedEpisode { modelContext.insert(deletedEpisode) }
            if let deletedMovie { modelContext.insert(deletedMovie) }
            historyError = saveError
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(WatchlistColor.accent)
            Text("No Viewing History Yet")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText)
            Text("When you log a movie or mark an episode as watched, the session is saved here. Rewatches are recorded separately.")
                .font(.system(size: 12))
                .foregroundStyle(WatchlistColor.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(36)
    }
}
