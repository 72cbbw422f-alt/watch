import Foundation
import SwiftData

/// Persists one next released, unwatched episode per series for instant
/// Progress rendering between app launches.
@Model
final class CachedNextEpisode {
    @Attribute(.unique) var stableID: String
    var seriesID: Int
    var episodeID: Int
    var name: String
    var overview: String
    var episodeNumber: Int
    var seasonNumber: Int
    var airDate: String?
    var runtime: Int?
    var stillPath: String?
    var voteAverage: Double
    var fetchedAt: Date

    init(seriesID: Int, episode: TVEpisode, fetchedAt: Date = .now) {
        self.seriesID = seriesID
        stableID = EpisodeProgress.makeStableID(seriesID: seriesID, seasonNumber: episode.seasonNumber, episodeNumber: episode.episodeNumber)
        episodeID = episode.id
        name = episode.name
        overview = episode.overview
        episodeNumber = episode.episodeNumber
        seasonNumber = episode.seasonNumber
        airDate = episode.airDate
        runtime = episode.runtime
        stillPath = episode.stillPath
        voteAverage = episode.voteAverage
        self.fetchedAt = fetchedAt
    }

    var episode: TVEpisode {
        TVEpisode(
            id: episodeID,
            name: name,
            overview: overview,
            episodeNumber: episodeNumber,
            seasonNumber: seasonNumber,
            airDate: airDate,
            runtime: runtime,
            stillPath: stillPath,
            voteAverage: voteAverage
        )
    }

    func update(with episode: TVEpisode, fetchedAt: Date = .now) {
        episodeID = episode.id
        name = episode.name
        overview = episode.overview
        episodeNumber = episode.episodeNumber
        seasonNumber = episode.seasonNumber
        airDate = episode.airDate
        runtime = episode.runtime
        stillPath = episode.stillPath
        voteAverage = episode.voteAverage
        self.fetchedAt = fetchedAt
    }
}
