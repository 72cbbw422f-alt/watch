import Foundation
import SwiftData

struct SeenrImportPreview {
    let newTitles: Int
    let matchingTitles: Int
    let newEpisodeStates: Int
    let newEpisodeHistory: Int
    let newMovieHistory: Int
    let newImportedRatings: Int
    let skippedTitles: Int
    let warnings: [String]
}

@ModelActor
actor SeenrImportDatabase {
    func preview(_ payload: SeenrImportPayload) throws -> SeenrImportPreview {
        let incomingTitles = (payload.shows + payload.movies).filter { Self.mappedStatus($0.status) != nil }
        let titleIDs = Array(Set(incomingTitles.map { "\($0.kind)-\($0.tmdbID)" }))
        let episodes = Self.episodeProgressCandidates(payload)
        let episodeEvents = Self.episodeEventCandidates(payload)
        let movieEvents = Self.movieEventCandidates(payload)
        let ratings = Self.ratingCandidates(payload)

        // Query only IDs present in this import. Fetching every row in five tables
        // made even the preview scale with the user's entire library.
        let existingTitles = try fetchLibraryIDs(titleIDs)
        let existingProgress = try fetchProgressIDs(Array(Set(episodes.map {
            EpisodeProgress.makeStableID(seriesID: $0.seriesID, seasonNumber: $0.season, episodeNumber: $0.number)
        })))
        let existingEpisodeEvents = try fetchEpisodeEventIDs(Array(Set(episodeEvents.map(\.id))))
        let existingMovieEvents = try fetchMovieEventIDs(Array(Set(movieEvents.map(\.id))))
        let existingRatingIDs = try fetchRatingIDs(Array(Set(ratings.map(\.stableID))))

        return SeenrImportPreview(
            newTitles: Set(titleIDs).subtracting(existingTitles).count,
            matchingTitles: Set(titleIDs).intersection(existingTitles).count,
            newEpisodeStates: episodes.filter {
                !existingProgress.contains(EpisodeProgress.makeStableID(
                    seriesID: $0.seriesID, seasonNumber: $0.season, episodeNumber: $0.number
                ))
            }.count,
            newEpisodeHistory: episodeEvents.filter { !existingEpisodeEvents.contains($0.id) }.count,
            newMovieHistory: movieEvents.filter { !existingMovieEvents.contains($0.id) }.count,
            newImportedRatings: Set(ratings.map(\.stableID)).subtracting(existingRatingIDs).count,
            skippedTitles: payload.shows.count + payload.movies.count - incomingTitles.count,
            warnings: payload.warnings + Self.unknownStatusWarnings(payload) + Self.incompleteWatchHistoryWarnings(payload)
        )
    }

    /// Additive and idempotent: existing library records and local-only records are untouched.
    /// Additive and idempotent. Inserts are committed in small batches so large imports
    /// yield to the UI instead of holding the main actor for one long transaction.
    func merge(
        _ payload: SeenrImportPayload,
        progress: @MainActor (Int, Int, String) -> Void = { _, _, _ in }
    ) async throws -> SeenrImportPreview {
        // Build import candidates before touching SwiftData. Existing rows are
        // fetched by candidate IDs only, rather than loading every record in each table.
        let titleRecords = payload.shows + payload.movies
        let incomingTitles = titleRecords.filter { Self.mappedStatus($0.status) != nil }
        let titleCandidates = Array(Set(incomingTitles.map { "\($0.kind)-\($0.tmdbID)" }))
        let episodeCandidates = Self.episodeProgressCandidates(payload)
        let episodeEvents = Self.episodeEventCandidates(payload)
        let movieEvents = Self.movieEventCandidates(payload)
        let ratings = Self.ratingCandidates(payload)

        var titleIDs = try fetchLibraryIDs(titleCandidates)
        var progressIDs = try fetchProgressIDs(Array(Set(episodeCandidates.map {
            EpisodeProgress.makeStableID(seriesID: $0.seriesID, seasonNumber: $0.season, episodeNumber: $0.number)
        })))
        var episodeEventIDs = try fetchEpisodeEventIDs(Array(Set(episodeEvents.map(\.id))))
        var movieEventIDs = try fetchMovieEventIDs(Array(Set(movieEvents.map(\.id))))
        var ratingIDs = try fetchRatingIDs(Array(Set(ratings.map(\.stableID))))

        let summary = SeenrImportPreview(
            newTitles: Set(titleCandidates).subtracting(titleIDs).count,
            matchingTitles: Set(titleCandidates).intersection(titleIDs).count,
            newEpisodeStates: episodeCandidates.filter {
                !progressIDs.contains(EpisodeProgress.makeStableID(
                    seriesID: $0.seriesID, seasonNumber: $0.season, episodeNumber: $0.number
                ))
            }.count,
            newEpisodeHistory: episodeEvents.filter { !episodeEventIDs.contains($0.id) }.count,
            newMovieHistory: movieEvents.filter { !movieEventIDs.contains($0.id) }.count,
            newImportedRatings: Set(ratings.map(\.stableID)).subtracting(ratingIDs).count,
            skippedTitles: titleRecords.count - incomingTitles.count,
            warnings: payload.warnings + Self.unknownStatusWarnings(payload) + Self.incompleteWatchHistoryWarnings(payload)
        )
        let totalWork = titleRecords.count + episodeCandidates.count + episodeEvents.count + movieEvents.count + ratings.count
        var processedWork = 0
        var pendingSaves = 0
        var currentStage = "Förbereder importen…"

        func advanceProgress() async {
            processedWork += 1
            if processedWork.isMultiple(of: 25) || processedWork == totalWork {
                await progress(processedWork, totalWork, currentStage)
            }
        }

        func checkCancellation() throws {
            guard !Task.isCancelled else {
                // Discard only the uncommitted batch. Earlier checkpoints stay
                // durable and the idempotent importer can safely resume later.
                modelContext.rollback()
                throw CancellationError()
            }
        }

        func checkpoint() async throws {
            do {
                try modelContext.save()
                pendingSaves = 0
            } catch {
                // A failed save must not leave inserted models pending in this
                // context, where an unrelated later save could commit them.
                modelContext.rollback()
                throw error
            }
            await Task.yield()
        }

        currentStage = "Importerar filmer och serier"
        await progress(0, totalWork, currentStage)
        for record in titleRecords {
            try checkCancellation()
            await advanceProgress()
            guard let status = Self.mappedStatus(record.status) else { continue }
            let stableID = "\(record.kind)-\(record.tmdbID)"
            guard titleIDs.insert(stableID).inserted else { continue }
            let kind: MediaKind = record.kind == "television" ? .television : .movie
            let yearDate = record.year.map { String(format: "%04d-01-01", $0) }
            let item = MediaItem(id: record.tmdbID, kind: kind, title: record.title, overview: "", releaseDate: yearDate)
            let entry = LibraryEntry(item: item, status: status)
            entry.dateAdded = record.addedAt ?? .now
            entry.dateUpdated = record.completedAt ?? record.startedAt ?? record.addedAt ?? .now
            entry.isFavorite = record.favorite
            entry.personalRating = record.rating.flatMap { (1...10).contains($0) ? $0 : nil }
            entry.personalNotes = record.review ?? ""
            modelContext.insert(entry)
            pendingSaves += 1
            if pendingSaves >= 250 { try await checkpoint() }
        }

        currentStage = "Importerar avsnittsprogress"
        await progress(processedWork, totalWork, currentStage)
        for record in episodeCandidates {
            try checkCancellation()
            await advanceProgress()
            let stableID = EpisodeProgress.makeStableID(seriesID: record.seriesID, seasonNumber: record.season, episodeNumber: record.number)
            guard progressIDs.insert(stableID).inserted else { continue }
            let episode = TVEpisode(id: record.episodeID, name: record.title, overview: "",
                                    episodeNumber: record.number, seasonNumber: record.season,
                                    airDate: record.airDate, runtime: nil, stillPath: nil, voteAverage: 0)
            let state = EpisodeProgress(seriesID: record.seriesID, episode: episode, isWatched: true)
            state.watchedAt = record.watchedAt
            modelContext.insert(state)
            pendingSaves += 1
            if pendingSaves >= 250 { try await checkpoint() }
        }

        currentStage = "Importerar avsnittshistorik"
        await progress(processedWork, totalWork, currentStage)
        for record in episodeEvents {
            try checkCancellation()
            await advanceProgress()
            guard episodeEventIDs.insert(record.id).inserted else { continue }
            modelContext.insert(EpisodeWatchEvent(
                id: record.id, seriesID: record.seriesID, episodeID: record.episodeID,
                seasonNumber: record.season, episodeNumber: record.number,
                episodeTitle: record.title, watchedAt: record.watchedAt, source: "seenr-import"
            ))
            pendingSaves += 1
            if pendingSaves >= 250 { try await checkpoint() }
        }

        currentStage = "Importerar filmhistorik"
        await progress(processedWork, totalWork, currentStage)
        for record in movieEvents {
            try checkCancellation()
            await advanceProgress()
            guard movieEventIDs.insert(record.id).inserted else { continue }
            modelContext.insert(MovieWatchEvent(
                id: record.id, tmdbID: record.tmdbID, title: record.title,
                posterPath: nil, watchedAt: record.watchedAt, source: "seenr-import"
            ))
            pendingSaves += 1
            if pendingSaves >= 250 { try await checkpoint() }
        }

        currentStage = "Importerar betyg"
        await progress(processedWork, totalWork, currentStage)
        for rating in ratings {
            try checkCancellation()
            await advanceProgress()
            guard ratingIDs.insert(rating.stableID).inserted else { continue }
            modelContext.insert(ImportedWorkRating(
                stableID: rating.stableID, kind: rating.kind, tmdbID: rating.tmdbID,
                seriesID: rating.seriesID, seasonNumber: rating.season,
                episodeNumber: rating.episode, title: rating.title, score: rating.score,
                review: rating.review, isSpoiler: rating.isSpoiler, createdAt: rating.createdAt
            ))
            pendingSaves += 1
            if pendingSaves >= 250 { try await checkpoint() }
        }

        try checkCancellation()
        if pendingSaves > 0 { try await checkpoint() }
        await progress(totalWork, totalWork, "Importen är klar")
        return summary
    }

    /// Completes missing artwork and localized metadata without serial network waits.
    /// TMDB requests run with bounded concurrency; SwiftData writes remain actor-isolated
    /// and are committed in moderate batches to avoid repeated UI query invalidations.
    func hydrateMissingMetadata(
        maximumEntries: Int? = nil,
        excludingStableIDs: Set<String> = [],
        progress: @MainActor (Int, Int, Int) -> Void
    ) async throws -> (updated: Int, failed: Int, total: Int, deferredStableIDs: [String], firstFailure: String?) {
        guard TMDBConfiguration.isConfigured else {
            throw TMDBError.missingAccessToken
        }

        // Posters are the essential artwork shown throughout the library.
        // For bounded background repairs, scan in date order and stop as soon
        // as the requested number of candidates is found. This avoids loading
        // the entire SwiftData library just to repair (for example) 24 titles.
        // Keep the full scan for explicit unbounded repairs, and normalize in
        // Swift so whitespace-only legacy paths are still detected.
        let entries: [LibraryEntry]
        if let maximumEntries {
            let limit = max(0, maximumEntries)
            var candidates: [LibraryEntry] = []
            let batchSize = 250
            var offset = 0

            while candidates.count < limit {
                var descriptor = FetchDescriptor<LibraryEntry>(
                    sortBy: [
                        SortDescriptor(\LibraryEntry.dateAdded, order: .reverse),
                        SortDescriptor(\LibraryEntry.stableID)
                    ]
                )
                descriptor.fetchLimit = batchSize
                descriptor.fetchOffset = offset
                let batch = try modelContext.fetch(descriptor)
                guard !batch.isEmpty else { break }

                for entry in batch where !excludingStableIDs.contains(entry.stableID) {
                    let posterIsInvalid = TMDBArtworkPath.normalized(entry.posterPath) == nil
                    let backdropIsMalformed = entry.backdropPath != nil
                        && TMDBArtworkPath.normalized(entry.backdropPath) == nil
                    if posterIsInvalid || backdropIsMalformed {
                        candidates.append(entry)
                        if candidates.count == limit { break }
                    }
                }
                offset += batch.count
            }
            entries = candidates
        } else {
            let allEntries = try modelContext.fetch(FetchDescriptor<LibraryEntry>())
            entries = allEntries.filter { entry in
                let posterIsInvalid = TMDBArtworkPath.normalized(entry.posterPath) == nil
                let backdropIsMalformed = entry.backdropPath != nil
                    && TMDBArtworkPath.normalized(entry.backdropPath) == nil
                return posterIsInvalid || backdropIsMalformed
            }.filter { !excludingStableIDs.contains($0.stableID) }
                .sorted {
                    if $0.dateAdded != $1.dateAdded { return $0.dateAdded > $1.dateAdded }
                    return $0.stableID < $1.stableID
                }
        }

        let total = entries.count
        guard total > 0 else {
            await progress(0, 0, 0)
            return (0, 0, 0, [], nil)
        }

        struct MetadataUpdate: Sendable {
            let stableID: String
            let title: String
            let overview: String
            let posterPath: String?
            let backdropPath: String?
            let releaseDate: String?
            let voteAverage: Double
            let failed: Bool
            let failureReason: String?
        }

        let requests = entries.map { (stableID: $0.stableID, item: $0.mediaItem) }
        let client = TMDBConfiguration.makeClient()
        let maximumConcurrentRequests = 2
        var nextIndex = 0
        var completed = 0
        var updated = 0
        var failed = 0
        var deferredStableIDs: [String] = []
        var firstFailure: String?
        var pendingUpdates: [MetadataUpdate] = []
        // Build this index once. Rebuilding it for every 100 completed requests
        // made large imports increasingly expensive (O(entries × batches)).
        let entriesByID = Dictionary(uniqueKeysWithValues: entries.map { ($0.stableID, $0) })

        func applyPendingUpdates() throws {
            guard !pendingUpdates.isEmpty else { return }
            for metadata in pendingUpdates where !metadata.failed {
                guard let entry = entriesByID[metadata.stableID] else { continue }
                if !metadata.title.isEmpty { entry.title = metadata.title }
                if !metadata.overview.isEmpty { entry.overview = metadata.overview }
                // Every entry in this repair batch had a missing or malformed
                // poster path. Replace it with a valid TMDB path or clear the bad
                // legacy value so the UI and the next repair cycle see it as missing.
                entry.posterPath = TMDBArtworkPath.normalized(metadata.posterPath)
                entry.backdropPath = TMDBArtworkPath.repaired(
                    existing: entry.backdropPath,
                    replacement: metadata.backdropPath
                )
                if let date = metadata.releaseDate { entry.releaseDate = date }
                if metadata.voteAverage > 0 { entry.voteAverage = metadata.voteAverage }
                updated += 1
            }
            do {
                try modelContext.save()
                pendingUpdates.removeAll(keepingCapacity: true)
            } catch {
                // Do not leave failed metadata mutations pending in this actor's
                // context, where a later unrelated save could commit them.
                modelContext.rollback()
                throw error
            }
        }

        var persistenceError: Error?

        await withTaskGroup(of: MetadataUpdate.self) { group in
            func addRequest(at index: Int) {
                let request = requests[index]
                group.addTask {
                    do {
                        let metadata = try await client.details(for: request.item)
                        return MetadataUpdate(
                            stableID: request.stableID,
                            title: metadata.title,
                            overview: metadata.overview,
                            posterPath: metadata.posterPath,
                            backdropPath: metadata.backdropPath,
                            releaseDate: metadata.releaseDate,
                            voteAverage: metadata.voteAverage,
                            failed: false,
                            failureReason: nil
                        )
                    } catch {
                        return MetadataUpdate(
                            stableID: request.stableID,
                            title: "",
                            overview: "",
                            posterPath: nil,
                            backdropPath: nil,
                            releaseDate: nil,
                            voteAverage: 0,
                            failed: true,
                            failureReason: error.localizedDescription
                        )
                    }
                }
            }

            for _ in 0..<min(maximumConcurrentRequests, requests.count) {
                addRequest(at: nextIndex)
                nextIndex += 1
            }

            while let result = await group.next() {
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }

                completed += 1
                if result.failed {
                    failed += 1
                    if firstFailure == nil {
                        firstFailure = result.failureReason
                    }
                    deferredStableIDs.append(result.stableID)
                } else if TMDBArtworkPath.normalized(result.posterPath) == nil {
                    // A successful TMDB response can legitimately have no poster,
                    // or still return a malformed path. Keep other metadata, but
                    // defer the entry so it cannot monopolize every repair batch.
                    deferredStableIDs.append(result.stableID)
                }
                pendingUpdates.append(result)

                if pendingUpdates.count >= 25 {
                    do {
                        try applyPendingUpdates()
                        await Task.yield()
                    } catch {
                        persistenceError = error
                        group.cancelAll()
                        break
                    }
                }

                // Avoid invalidating the settings view for every single title.
                // Progress is reported in small milestones rather than 661 UI updates.
                if completed.isMultiple(of: 10) || completed == total {
                    await progress(completed, total, failed)
                }

                if nextIndex < requests.count {
                    addRequest(at: nextIndex)
                    nextIndex += 1
                }
            }
        }

        if let persistenceError {
            throw persistenceError
        }

        // A cancelled repair may have completed earlier save batches. Do not
        // commit the final in-memory batch or report success for a partial run.
        do {
            try Task.checkCancellation()
        } catch {
            // Discard only the uncommitted metadata batch. Earlier checkpoints
            // remain durable and can be safely retried on the next repair.
            modelContext.rollback()
            throw error
        }
        try applyPendingUpdates()
        return (updated, failed, total, deferredStableIDs, firstFailure)
    }

    // SwiftData predicates are evaluated by the persistent store. Keep each
    // IN-query bounded so very large exports do not create oversized predicates.
    private func fetchLibraryIDs(_ ids: [String]) throws -> Set<String> {
        var found = Set<String>()
        for batch in ids.chunked(into: 400) {
            let descriptor = FetchDescriptor<LibraryEntry>(
                predicate: #Predicate { batch.contains($0.stableID) }
            )
            found.formUnion(try modelContext.fetch(descriptor).map(\.stableID))
        }
        return found
    }

    private func fetchProgressIDs(_ ids: [String]) throws -> Set<String> {
        var found = Set<String>()
        for batch in ids.chunked(into: 400) {
            let descriptor = FetchDescriptor<EpisodeProgress>(
                predicate: #Predicate { batch.contains($0.stableID) }
            )
            found.formUnion(try modelContext.fetch(descriptor).map(\.stableID))
        }
        return found
    }

    private func fetchEpisodeEventIDs(_ ids: [UUID]) throws -> Set<UUID> {
        var found = Set<UUID>()
        for batch in ids.chunked(into: 400) {
            let descriptor = FetchDescriptor<EpisodeWatchEvent>(
                predicate: #Predicate { batch.contains($0.id) }
            )
            found.formUnion(try modelContext.fetch(descriptor).map(\.id))
        }
        return found
    }

    private func fetchMovieEventIDs(_ ids: [UUID]) throws -> Set<UUID> {
        var found = Set<UUID>()
        for batch in ids.chunked(into: 400) {
            let descriptor = FetchDescriptor<MovieWatchEvent>(
                predicate: #Predicate { batch.contains($0.id) }
            )
            found.formUnion(try modelContext.fetch(descriptor).map(\.id))
        }
        return found
    }

    private func fetchRatingIDs(_ ids: [String]) throws -> Set<String> {
        var found = Set<String>()
        for batch in ids.chunked(into: 400) {
            let descriptor = FetchDescriptor<ImportedWorkRating>(
                predicate: #Predicate { batch.contains($0.stableID) }
            )
            found.formUnion(try modelContext.fetch(descriptor).map(\.stableID))
        }
        return found
    }

    private struct RatingCandidate {
        let stableID: String
        let kind: String
        let tmdbID: Int
        let seriesID: Int?
        let season: Int?
        let episode: Int?
        let title: String
        let score: Double
        let review: String?
        let isSpoiler: Bool
        let createdAt: Date?
    }

    private static func ratingCandidates(_ payload: SeenrImportPayload) -> [RatingCandidate] {
        payload.ratings.filter { rating in
            guard ["season", "episode"].contains(rating.kind), (0...10).contains(rating.score),
                  let seriesID = rating.seriesID, seriesID > 0,
                  let season = rating.season, season >= 0 else { return false }
            if rating.kind == "episode" {
                guard let episode = rating.episode, episode > 0 else { return false }
            }
            return true
        }
            .map { rating in
                let identity = "\(rating.kind)|\(rating.tmdbID)|\(rating.seriesID ?? 0)|\(rating.season ?? 0)|\(rating.episode ?? 0)|\(rating.createdAt?.timeIntervalSince1970 ?? 0)|\(rating.score)|\(rating.title)|\(rating.review ?? "")|\(rating.isSpoiler)"
                return RatingCandidate(
                    stableID: identity, kind: rating.kind, tmdbID: rating.tmdbID,
                    seriesID: rating.seriesID, season: rating.season, episode: rating.episode,
                    title: rating.title, score: rating.score, review: rating.review,
                    isSpoiler: rating.isSpoiler, createdAt: rating.createdAt
                )
            }
    }

    private struct EpisodeProgressCandidate {
        let seriesID: Int
        let season: Int
        let number: Int
        let episodeID: Int
        let hasValidatedTMDBID: Bool
        let title: String
        let airDate: String?
        let watchedAt: Date?
    }

    private static func episodeProgressCandidates(_ payload: SeenrImportPayload) -> [EpisodeProgressCandidate] {
        var candidates: [String: EpisodeProgressCandidate] = [:]

        for episode in payload.episodes where episode.seriesID > 0 && episode.season >= 0 && episode.number > 0 {
            let key = EpisodeProgress.makeStableID(seriesID: episode.seriesID, seasonNumber: episode.season, episodeNumber: episode.number)
            let dates = episode.dates + (episode.watchedAt.map { [$0] } ?? [])
            let latestDate = dates.max()
            if let existing = candidates[key] {
                candidates[key] = EpisodeProgressCandidate(
                    seriesID: existing.seriesID, season: existing.season, number: existing.number,
                    // Prefer a validated TMDB episode ID if any duplicate export row
                    // contains one. An earlier malformed optional ID must not leave
                    // the merged progress record stuck with the episode-number fallback.
                    episodeID: episode.tmdbID ?? existing.episodeID,
                    hasValidatedTMDBID: existing.hasValidatedTMDBID || episode.tmdbID != nil,
                    title: existing.title, airDate: existing.airDate,
                    watchedAt: [existing.watchedAt, latestDate].compactMap { $0 }.max()
                )
            } else {
                candidates[key] = EpisodeProgressCandidate(
                    seriesID: episode.seriesID, season: episode.season, number: episode.number,
                    episodeID: episode.tmdbID ?? episode.number,
                    hasValidatedTMDBID: episode.tmdbID != nil,
                    title: episode.title, airDate: episode.airDate, watchedAt: latestDate
                )
            }
        }

        for viewing in payload.viewings where viewing.kind == "episode" {
            guard let seriesID = viewing.seriesID, let season = viewing.season,
                  let number = viewing.episode, seriesID > 0, season >= 0, number > 0 else { continue }
            let key = EpisodeProgress.makeStableID(seriesID: seriesID, seasonNumber: season, episodeNumber: number)
            if let existing = candidates[key] {
                candidates[key] = EpisodeProgressCandidate(
                    seriesID: existing.seriesID, season: existing.season, number: existing.number,
                    // A validated viewing ID may fill a missing aggregate ID, but
                    // a fallback episode number must never replace a real TMDB ID.
                    episodeID: viewing.hasValidTMDBID && !existing.hasValidatedTMDBID
                        ? viewing.tmdbID : existing.episodeID,
                    hasValidatedTMDBID: existing.hasValidatedTMDBID || viewing.hasValidTMDBID,
                    title: existing.title, airDate: existing.airDate,
                    watchedAt: [existing.watchedAt, viewing.watchedAt].compactMap { $0 }.max()
                )
            } else {
                candidates[key] = EpisodeProgressCandidate(
                    seriesID: seriesID, season: season, number: number, episodeID: viewing.tmdbID,
                    hasValidatedTMDBID: viewing.hasValidTMDBID,
                    title: viewing.title, airDate: nil, watchedAt: viewing.watchedAt
                )
            }
        }
        return Array(candidates.values)
    }

    private struct EpisodeEvent {
        let id: UUID
        let seriesID: Int
        let episodeID: Int
        let season: Int
        let number: Int
        let title: String
        let watchedAt: Date
    }

    private struct MovieEvent {
        let id: UUID
        let tmdbID: Int
        let title: String
        let watchedAt: Date
    }

    /// Merge both history sources. Their deterministic identities collapse duplicate
    /// representations of the same watch while retaining distinct rewatch dates.
    private static func episodeEventCandidates(_ payload: SeenrImportPayload) -> [EpisodeEvent] {
        var events: [UUID: EpisodeEvent] = [:]
        for viewing in payload.viewings where viewing.kind == "episode" {
            guard let seriesID = viewing.seriesID, let season = viewing.season,
                  let number = viewing.episode, seriesID > 0, season >= 0, number > 0 else { continue }
            let key = "episode|\(seriesID)|\(season)|\(number)|\(viewing.watchedAt.timeIntervalSince1970)"
            let id = eventID(key)
            let episodeID = events[id].map {
                viewing.hasValidTMDBID ? viewing.tmdbID : $0.episodeID
            } ?? viewing.tmdbID
            events[id] = EpisodeEvent(
                id: id, seriesID: seriesID, episodeID: episodeID,
                season: season, number: number,
                title: events[id]?.title ?? viewing.title, watchedAt: viewing.watchedAt
            )
        }
        for episode in payload.episodes {
            var dates = episode.dates
            if let watchedAt = episode.watchedAt, !dates.contains(watchedAt) {
                dates.append(watchedAt)
            }
            for watchedAt in dates {
                let key = "episode|\(episode.seriesID)|\(episode.season)|\(episode.number)|\(watchedAt.timeIntervalSince1970)"
                let id = eventID(key)
                let episodeID = episode.tmdbID ?? events[id]?.episodeID ?? episode.number
                events[id] = EpisodeEvent(
                    id: id, seriesID: episode.seriesID, episodeID: episodeID,
                    season: episode.season, number: episode.number,
                    title: events[id]?.title ?? episode.title, watchedAt: watchedAt
                )
            }
        }
        return Array(events.values)
    }

    private static func movieEventCandidates(_ payload: SeenrImportPayload) -> [MovieEvent] {
        var events: [UUID: MovieEvent] = [:]
        for viewing in payload.viewings where viewing.kind == "movie" {
            let id = eventID("movie|\(viewing.tmdbID)|\(viewing.watchedAt.timeIntervalSince1970)")
            events[id] = MovieEvent(id: id, tmdbID: viewing.tmdbID, title: viewing.title, watchedAt: viewing.watchedAt)
        }
        for movie in payload.movies {
            var dates = movie.dates
            if let firstWatch = movie.watchedAt, !dates.contains(firstWatch) {
                dates.append(firstWatch)
            }
            for watchedAt in dates {
                let id = eventID("movie|\(movie.tmdbID)|\(watchedAt.timeIntervalSince1970)")
                events[id] = events[id] ?? MovieEvent(id: id, tmdbID: movie.tmdbID, title: movie.title, watchedAt: watchedAt)
            }
        }
        return Array(events.values)
    }

    private static func mappedStatus(_ raw: String) -> LibraryStatus? {
        switch raw.lowercased() {
        case "watchlist", "want_to_watch", "planned": .wantToWatch
        case "watching", "in_progress": .watching
        case "completed", "watched", "up_to_date", "uptodate": .watched
        case "dropped", "abandoned", "cancelled", "canceled": .dropped
        case "monitoring", "upcoming", "returning": .monitoring
        default: nil
        }
    }

    private static func unknownStatusWarnings(_ payload: SeenrImportPayload) -> [String] {
        let unknown = Set((payload.shows + payload.movies).map(\.status).filter { Self.mappedStatus($0) == nil })
        return unknown.sorted().map { "Statusen '\($0)' känns inte igen och titlar med den statusen hoppas över." }
    }

    private static func incompleteWatchHistoryWarnings(_ payload: SeenrImportPayload) -> [String] {
        let movieViewingDates = Dictionary(
            grouping: payload.viewings.filter { $0.kind == "movie" },
            by: \.tmdbID
        ).mapValues { Set($0.map(\.watchedAt)) }
        let episodeViewingDates = Dictionary(
            grouping: payload.viewings.filter {
                $0.kind == "episode" && $0.seriesID != nil && $0.season != nil && $0.episode != nil
            },
            by: { "\($0.seriesID!)|\($0.season!)|\($0.episode!)" }
        ).mapValues { Set($0.map(\.watchedAt)) }

        // Movie-level play counts describe movie viewings. A show's "plays" value
        // is an aggregate series statistic, not a count of dated title-level viewings;
        // episode history is checked separately below.
        let moviesWithMissingDates = payload.movies.filter { record in
            let dates = record.dates + (record.watchedAt.map { [$0] } ?? [])
                + Array(movieViewingDates[record.tmdbID] ?? [])
            return record.watchCount > Set(dates).count
        }.count
        let episodesWithMissingDates = payload.episodes.filter { record in
            let key = "\(record.seriesID)|\(record.season)|\(record.number)"
            let dates = record.dates + (record.watchedAt.map { [$0] } ?? [])
                + Array(episodeViewingDates[key] ?? [])
            return record.watchCount > Set(dates).count
        }.count

        guard moviesWithMissingDates > 0 || episodesWithMissingDates > 0 else { return [] }
        return ["Seenr anger antal visningar som överstiger antalet sparade datum för \(moviesWithMissingDates) filmer och \(episodesWithMissingDates) avsnitt. Extra visningar utan datum kan inte återskapas som separata historikhändelser."]
    }

    /// Stable UUID derived from the source event identity so importing the same export twice is safe.
    private static func eventID(_ value: String) -> UUID {
        func hash(_ input: String, seed: UInt64) -> UInt64 {
            input.utf8.reduce(seed) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        }
        let a = hash(value, seed: 14_695_981_039_346_656_037)
        let b = hash(value, seed: 10_995_116_282_11)
        let raw = String(format: "%08x-%04x-%04x-%04x-%012llx",
                         UInt32(truncatingIfNeeded: a >> 32),
                         UInt16(truncatingIfNeeded: a >> 16),
                         UInt16(truncatingIfNeeded: a) | 0x5000,
                         UInt16(truncatingIfNeeded: b >> 48) | 0x8000,
                         b & 0x0000_FFFF_FFFF_FFFF)
        return UUID(uuidString: raw) ?? UUID()
    }
}


/// Main-actor entry points create a dedicated SwiftData actor from the shared container.
/// No ModelContext or SwiftData model instances cross the actor boundary.
@MainActor
enum SeenrImportService {
    static func preview(_ payload: SeenrImportPayload, in context: ModelContext) async throws -> SeenrImportPreview {
        let database = SeenrImportDatabase(modelContainer: context.container)
        return try await database.preview(payload)
    }

    static func merge(
        _ payload: SeenrImportPayload,
        into context: ModelContext,
        progress: @MainActor (Int, Int, String) -> Void = { _, _, _ in }
    ) async throws -> SeenrImportPreview {
        let database = SeenrImportDatabase(modelContainer: context.container)
        return try await database.merge(payload, progress: progress)
    }

    static func hydrateMissingMetadata(
        in context: ModelContext,
        maximumEntries: Int? = nil,
        excludingStableIDs: Set<String> = [],
        progress: @MainActor @escaping (Int, Int, Int) -> Void
    ) async throws -> (updated: Int, failed: Int, total: Int, deferredStableIDs: [String], firstFailure: String?) {
        let database = SeenrImportDatabase(modelContainer: context.container)
        return try await database.hydrateMissingMetadata(
            maximumEntries: maximumEntries,
            excludingStableIDs: excludingStableIDs,
            progress: progress
        )
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0, !isEmpty else { return [] }
        return stride(from: 0, to: count, by: size).map { start in
            Array(self[start..<Swift.min(start + size, count)])
        }
    }
}
