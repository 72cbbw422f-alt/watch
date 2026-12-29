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

    private var historyRows: [ViewingHistoryRow] {
        // Resolve the series-name lookup once. Accessing the computed property
        // inside the map rebuilt the full dictionary for every history event.
        let namesBySeriesID = seriesNames
        let episodeRows = events.map { event in
            ViewingHistoryRow(
                id: "episode-\(event.id.uuidString)",
                date: event.watchedAt,
                title: namesBySeriesID[event.seriesID] ?? "Series",
                detail: "S\(String(format: "%02d", event.seasonNumber))E\(String(format: "%02d", event.episodeNumber)) · \(event.episodeTitle)",
                symbol: "tv",
                source: event.sourceRawValue,
                episodeEvent: event,
                movieEvent: nil
            )
        }
        let filmRows = movieEvents.map { event in
            ViewingHistoryRow(
                id: "movie-\(event.id.uuidString)",
                date: event.watchedAt,
                title: event.title,
                detail: "Movie",
                symbol: "film",
                source: event.sourceRawValue,
                episodeEvent: nil,
                movieEvent: event
            )
        }
        return (episodeRows + filmRows).sorted { $0.date > $1.date }
    }

    private var historySections: [ViewingHistorySection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: historyRows) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in
            ViewingHistorySection(
                date: day,
                rows: (grouped[day] ?? []).sorted { $0.date > $1.date }
            )
        }
    }

    private func sectionTitle(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "TODAY" }
        if calendar.isDateInYesterday(date) { return "YESTERDAY" }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()).uppercased()
    }

    var body: some View {
        // Build lookup tables once per view update. Filtering the complete event
        // arrays separately for every history row scales poorly after large imports.
        let episodeRewatchCounts = Dictionary(grouping: events, by: \.episodeStableID)
            .mapValues { max($0.count - 1, 0) }
        let movieRewatchCounts = Dictionary(grouping: movieEvents, by: \.tmdbID)
            .mapValues { max($0.count - 1, 0) }

        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            if events.isEmpty && movieEvents.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(historySections) { section in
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
                                        Label("Remove", systemImage: "trash")
                                    }
                                }
                                .contextMenu {
                                    Button(role: .destructive) {
                                        pendingDeletion = row
                                    } label: {
                                        Label("Remove viewing", systemImage: "trash")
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
                                            Label("Clear rewatches (\(additionalCount))", systemImage: "arrow.uturn.backward")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .listStyle(.plain)
            }
        }
        .navigationTitle("Viewing History")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Remove this viewing?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove viewing", role: .destructive) {
                deletePendingViewing()
            }
            Button("Cancel", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            Text("Only the selected viewing will be deleted. Other history and the title's watched status won't be affected.")
        }
        .confirmationDialog(
            "Clear rewatches?",
            isPresented: Binding(
                get: { pendingRewatchCleanup != nil },
                set: { if !$0 { pendingRewatchCleanup = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Clear rewatches", role: .destructive) {
                clearAdditionalViewings()
            }
            Button("Cancel", role: .cancel) {
                pendingRewatchCleanup = nil
            }
        } message: {
            Text("All additional viewings of this movie or episode will be deleted. The first recorded viewing and the title's watched status will be kept.")
        }
        .alert("Couldn't update history", isPresented: Binding(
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

        var deletedCount = 0
        if let event = row.movieEvent {
            let matching = movieEvents.filter { $0.tmdbID == event.tmdbID }
            let extras = WatchHistoryCleanup.additionalEventsToDelete(
                from: matching,
                watchedAt: { $0.watchedAt },
                identity: { $0.id.uuidString }
            )
            for extraViewing in extras {
                modelContext.delete(extraViewing)
                deletedCount += 1
            }
        } else if let event = row.episodeEvent {
            let matching = events.filter { $0.episodeStableID == event.episodeStableID }
            let extras = WatchHistoryCleanup.additionalEventsToDelete(
                from: matching,
                watchedAt: { $0.watchedAt },
                identity: { $0.id.uuidString }
            )
            for extraViewing in extras {
                modelContext.delete(extraViewing)
                deletedCount += 1
            }
        } else {
            return
        }

        guard deletedCount > 0 else { return }
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            historyError = error.localizedDescription
        }
    }

    private func deletePendingViewing() {
        guard let row = pendingDeletion else { return }
        pendingDeletion = nil
        if let event = row.episodeEvent {
            modelContext.delete(event)
        } else if let event = row.movieEvent {
            modelContext.delete(event)
        } else {
            return
        }
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            historyError = error.localizedDescription
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(WatchlistColor.accent)
            Text("No viewing history yet")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText)
            Text("When you record a movie viewing or mark an episode as watched, the event is saved here. Rewatches are recorded separately.")
                .font(.system(size: 12))
                .foregroundStyle(WatchlistColor.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(36)
    }
}
