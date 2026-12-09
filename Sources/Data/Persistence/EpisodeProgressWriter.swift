import Foundation
import SwiftData

/// Persists individual episode progress away from SwiftUI's main actor.
@ModelActor
actor EpisodeProgressWriter {
    func setWatched(_ watched: Bool, seriesID: Int, episode: TVEpisode) throws {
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
            return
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
    }
}
