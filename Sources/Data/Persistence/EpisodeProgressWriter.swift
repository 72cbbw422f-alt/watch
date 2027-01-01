import Foundation
import SwiftData

/// Persists individual episode progress away from SwiftUI's main actor.
@ModelActor
actor EpisodeProgressWriter {
    /// Backwards-compatible entry point for detail screens that do not need
    /// the next queue item returned to the caller.
    func setWatched(_ watched: Bool, seriesID: Int, episode: TVEpisode) throws {
        _ = try setWatched(
            watched,
            seriesID: seriesID,
            episode: episode,
            todayISODate: UpcomingDateFormatting.todayISODate()
        )
    }

    func setWatched(_ watched: Bool, seriesID: Int, episode: TVEpisode, todayISODate: String) throws -> TVEpisode? {
        let stableID = EpisodeProgress.makeStableID(
            seriesID: seriesID,
            seasonNumber: episode.seasonNumber,
            episodeNumber: episode.episodeNumber
        )
        let descriptor = FetchDescriptor<EpisodeProgress>(
            predicate: #Predicate<EpisodeProgress> { $0.stableID == stableID }
        )
        let existing = try modelContext.fetch(descriptor).first
        let wasWatched = existing?.isWatched ?? false

        if let existing {
            existing.setWatched(watched)
        } else if watched {
            modelContext.insert(EpisodeProgress(seriesID: seriesID, episode: episode, isWatched: true))
        } else {
            return nil
        }

        // Keep the viewing event log consistent with the progress state.
        if watched && !wasWatched {
            modelContext.insert(EpisodeWatchEvent(seriesID: seriesID, episode: episode))
        }

        do {
            try modelContext.save()
        } catch {
            // This actor owns an isolated context. Roll back the progress row and
            // any viewing event together so a later write cannot persist a
            // partially failed operation.
            modelContext.rollback()
            throw error
        }

        // The progress write is already committed. A secondary cache read must
        // never turn that successful write into an apparent failure at the caller,
        // which would otherwise roll back its optimistic UI despite saved data.
        do {
            let cachedDescriptor = FetchDescriptor<CachedNextEpisode>(
                predicate: #Predicate<CachedNextEpisode> { $0.seriesID == seriesID },
                sortBy: [SortDescriptor(\.seasonNumber), SortDescriptor(\.episodeNumber)]
            )
            let cachedRows = try modelContext.fetch(cachedDescriptor)
            let watchedDescriptor = FetchDescriptor<EpisodeProgress>(
                predicate: #Predicate<EpisodeProgress> { $0.seriesID == seriesID && $0.isWatched }
            )
            let watchedIDs = Set(try modelContext.fetch(watchedDescriptor).map(\.stableID))
            return cachedRows.first { row in
                guard row.seasonNumber > 0,
                      row.episodeNumber > 0,
                      row.airDate.map({ UpcomingDateFormatting.isOnOrBefore($0, today: todayISODate) }) == true else { return false }
                return !watchedIDs.contains(row.stableID)
            }?.episode
        } catch {
            // The caller can still render from its persisted local cache on the
            // next refresh. Do not report the already-saved watched transition
            // as failed merely because this optional queue lookup failed.
            return nil
        }
    }


    /// Persists an entire season as one isolated model-actor transaction.
    /// The caller updates its optimistic rows before awaiting this operation.
    func setSeasonWatched(_ watched: Bool, seriesID: Int, episodes: [TVEpisode]) throws {
        guard !episodes.isEmpty else { return }

        let descriptor = FetchDescriptor<EpisodeProgress>(
            predicate: #Predicate<EpisodeProgress> { $0.seriesID == seriesID }
        )
        do {
            let existingByID = Dictionary(
                try modelContext.fetch(descriptor).map { ($0.stableID, $0) },
                uniquingKeysWith: { first, _ in first }
            )

            for episode in episodes {
                let stableID = EpisodeProgress.makeStableID(
                    seriesID: seriesID,
                    seasonNumber: episode.seasonNumber,
                    episodeNumber: episode.episodeNumber
                )
                let existing = existingByID[stableID]
                let wasWatched = existing?.isWatched ?? false

                if let existing {
                    existing.setWatched(watched)
                } else if watched {
                    modelContext.insert(EpisodeProgress(seriesID: seriesID, episode: episode, isWatched: true))
                }

                // Preserve one viewing-history event for each unseen-to-seen transition.
                if watched && !wasWatched {
                    modelContext.insert(EpisodeWatchEvent(seriesID: seriesID, episode: episode))
                }
            }

            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    func cachedEpisodes(for seriesID: Int) throws -> [TVEpisode] {
        let descriptor = FetchDescriptor<CachedNextEpisode>(
            predicate: #Predicate<CachedNextEpisode> { $0.seriesID == seriesID },
            sortBy: [SortDescriptor(\.seasonNumber), SortDescriptor(\.episodeNumber)]
        )
        return try modelContext.fetch(descriptor).map(\.episode)
    }

    func watchedStableIDs(for seriesID: Int) throws -> Set<String> {
        let descriptor = FetchDescriptor<EpisodeProgress>(
            predicate: #Predicate<EpisodeProgress> { $0.seriesID == seriesID && $0.isWatched }
        )
        return Set(try modelContext.fetch(descriptor).map(\.stableID))
    }

    /// Performs the final aired-episode comparison on the model actor rather
    /// than the UI actor. The caller supplies the cached and remotely fetched
    /// episode metadata; this actor owns the watched-state fetch and set work.
    func hasWatchedAllAiredEpisodes(
        seriesID: Int,
        episodes: [TVEpisode],
        todayISODate: String,
        including justWatchedID: String? = nil
    ) throws -> Bool {
        let airedEpisodeIDs = Set(episodes.compactMap { episode -> String? in
            guard episode.seasonNumber > 0,
                  episode.episodeNumber > 0,
                  episode.airDate.map({ UpcomingDateFormatting.isOnOrBefore($0, today: todayISODate) }) == true else { return nil }
            return EpisodeProgress.makeStableID(
                seriesID: seriesID,
                seasonNumber: episode.seasonNumber,
                episodeNumber: episode.episodeNumber
            )
        })
        guard !airedEpisodeIDs.isEmpty else { return false }

        let watchedDescriptor = FetchDescriptor<EpisodeProgress>(
            predicate: #Predicate<EpisodeProgress> { $0.seriesID == seriesID && $0.isWatched }
        )
        var watchedIDs = Set(try modelContext.fetch(watchedDescriptor).map(\.stableID))
        if let justWatchedID {
            watchedIDs.insert(justWatchedID)
        }
        return airedEpisodeIDs.isSubset(of: watchedIDs)
    }
}
