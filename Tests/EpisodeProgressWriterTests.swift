import XCTest
import SwiftData
@testable import WATCHLIST

final class EpisodeProgressWriterTests: XCTestCase {
    private func makeEpisode() throws -> TVEpisode {
        let json = """
        {
          "id": 62085,
          "name": "Pilot",
          "overview": "The first episode",
          "episode_number": 1,
          "season_number": 1,
          "air_date": "2008-01-20",
          "runtime": 58,
          "still_path": null,
          "vote_average": 8.1
        }
        """
        return try JSONDecoder().decode(TVEpisode.self, from: Data(json.utf8))
    }

    func testRepeatedWatchedWriteDoesNotCreateDuplicateViewingEvent() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: EpisodeProgress.self,
            EpisodeWatchEvent.self,
            CachedNextEpisode.self,
            configurations: configuration
        )
        let writer = EpisodeProgressWriter(modelContainer: container)
        let episode = try makeEpisode()

        try await writer.setWatched(true, seriesID: 1396, episode: episode, todayISODate: "2026-12-14")
        try await writer.setWatched(true, seriesID: 1396, episode: episode, todayISODate: "2026-12-14")

        let context = ModelContext(container)
        let progress = try context.fetch(FetchDescriptor<EpisodeProgress>())
        let events = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())

        XCTAssertEqual(progress.count, 1)
        XCTAssertTrue(progress[0].isWatched)
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].episodeStableID, progress[0].stableID)
    }

    func testRewatchAfterResetCreatesNewViewingEventAndPreservesHistory() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: EpisodeProgress.self,
            EpisodeWatchEvent.self,
            CachedNextEpisode.self,
            configurations: configuration
        )
        let writer = EpisodeProgressWriter(modelContainer: container)
        let episode = try makeEpisode()

        try await writer.setWatched(true, seriesID: 1396, episode: episode, todayISODate: "2026-12-14")
        try await writer.setWatched(false, seriesID: 1396, episode: episode, todayISODate: "2026-12-14")
        try await writer.setWatched(true, seriesID: 1396, episode: episode, todayISODate: "2026-12-14")

        let context = ModelContext(container)
        let progress = try context.fetch(FetchDescriptor<EpisodeProgress>())
        let events = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())

        XCTAssertEqual(progress.count, 1)
        XCTAssertTrue(progress[0].isWatched)
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(Set(events.map(\.episodeStableID)), Set([progress[0].stableID]))
        XCTAssertEqual(Set(events.map(\.id)).count, 2)
    }

    func testSeasonBulkWritePersistsProgressAndOneEventPerNewlyWatchedEpisode() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: EpisodeProgress.self,
            EpisodeWatchEvent.self,
            CachedNextEpisode.self,
            configurations: configuration
        )
        let writer = EpisodeProgressWriter(modelContainer: container)
        let first = try makeEpisode()
        let secondJSON = """
        {
          "id": 62086,
          "name": "Second episode",
          "overview": "The second episode",
          "episode_number": 2,
          "season_number": 1,
          "air_date": "2008-01-27",
          "runtime": 58,
          "still_path": null,
          "vote_average": 8.0
        }
        """
        let second = try JSONDecoder().decode(TVEpisode.self, from: Data(secondJSON.utf8))

        try await writer.setSeasonWatched(true, seriesID: 1396, episodes: [first, second])
        // Repeating the same action must not duplicate history events.
        try await writer.setSeasonWatched(true, seriesID: 1396, episodes: [first, second])

        let context = ModelContext(container)
        let progress = try context.fetch(FetchDescriptor<EpisodeProgress>())
        let events = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())

        XCTAssertEqual(progress.count, 2)
        XCTAssertTrue(progress.allSatisfy(\.isWatched))
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(Set(events.map(\.episodeStableID)), Set(progress.map(\.stableID)))
    }

func testSeasonBulkUnmarkPreservesHistoryAndRemarkCreatesNewEvents() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: EpisodeProgress.self,
            EpisodeWatchEvent.self,
            CachedNextEpisode.self,
            configurations: configuration
        )
        let writer = EpisodeProgressWriter(modelContainer: container)
        let first = try makeEpisode()
        let secondJSON = """
        {
          "id": 62086,
          "name": "Second episode",
          "overview": "The second episode",
          "episode_number": 2,
          "season_number": 1,
          "air_date": "2008-01-27",
          "runtime": 58,
          "still_path": null,
          "vote_average": 8.0
        }
        """
        let second = try JSONDecoder().decode(TVEpisode.self, from: Data(secondJSON.utf8))
        let episodes = [first, second]

        try await writer.setSeasonWatched(true, seriesID: 1396, episodes: episodes)
        try await writer.setSeasonWatched(false, seriesID: 1396, episodes: episodes)

        let context = ModelContext(container)
        let progressAfterUnmark = try context.fetch(FetchDescriptor<EpisodeProgress>())
        let historyAfterUnmark = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())
        XCTAssertEqual(progressAfterUnmark.count, 2)
        XCTAssertTrue(progressAfterUnmark.allSatisfy { !$0.isWatched })
        XCTAssertEqual(historyAfterUnmark.count, 2)

        try await writer.setSeasonWatched(true, seriesID: 1396, episodes: episodes)
        let progressAfterRemark = try context.fetch(FetchDescriptor<EpisodeProgress>())
        let historyAfterRemark = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())
        XCTAssertEqual(progressAfterRemark.count, 2)
        XCTAssertTrue(progressAfterRemark.allSatisfy(\.isWatched))
        XCTAssertEqual(historyAfterRemark.count, 4)
        XCTAssertEqual(Set(historyAfterRemark.map(\.episodeStableID)), Set(progressAfterRemark.map(\.stableID)))
        XCTAssertEqual(Set(historyAfterRemark.map(\.id)).count, 4)
    }

func testCaughtUpCheckUsesPersistedAiredEpisodesAndIgnoresFutureEpisodes() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: EpisodeProgress.self,
            EpisodeWatchEvent.self,
            CachedNextEpisode.self,
            configurations: configuration
        )
        let writer = EpisodeProgressWriter(modelContainer: container)
        let first = try makeEpisode()
        let secondJSON = """
        {
          "id": 62086,
          "name": "Second episode",
          "overview": "The second episode",
          "episode_number": 2,
          "season_number": 1,
          "air_date": "2008-01-27",
          "runtime": 58,
          "still_path": null,
          "vote_average": 8.0
        }
        """
        let futureJSON = """
        {
          "id": 62087,
          "name": "Future episode",
          "overview": "Not aired yet",
          "episode_number": 3,
          "season_number": 1,
          "air_date": "2027-01-10",
          "runtime": 58,
          "still_path": null,
          "vote_average": 8.0
        }
        """
        let second = try JSONDecoder().decode(TVEpisode.self, from: Data(secondJSON.utf8))
        let future = try JSONDecoder().decode(TVEpisode.self, from: Data(futureJSON.utf8))

        _ = try await writer.setWatched(true, seriesID: 1396, episode: first, todayISODate: "2026-12-26")
        let caughtUpBeforeSecond = try await writer.hasWatchedAllAiredEpisodes(
            seriesID: 1396,
            episodes: [first, second, future],
            todayISODate: "2026-12-26",
            including: EpisodeProgress.makeStableID(seriesID: 1396, seasonNumber: first.seasonNumber, episodeNumber: first.episodeNumber)
        )
        XCTAssertFalse(caughtUpBeforeSecond)

        _ = try await writer.setWatched(true, seriesID: 1396, episode: second, todayISODate: "2026-12-26")
        let caughtUpAfterSecond = try await writer.hasWatchedAllAiredEpisodes(
            seriesID: 1396,
            episodes: [first, second, future],
            todayISODate: "2026-12-26",
            including: EpisodeProgress.makeStableID(seriesID: 1396, seasonNumber: second.seasonNumber, episodeNumber: second.episodeNumber)
        )
        XCTAssertTrue(caughtUpAfterSecond)

        // Bulk season completion has already persisted every changed episode,
        // so the return-watch check must also work without an optimistic ID.
        let caughtUpFromPersistedState = try await writer.hasWatchedAllAiredEpisodes(
            seriesID: 1396,
            episodes: [first, second, future],
            todayISODate: "2026-12-26"
        )
        XCTAssertTrue(caughtUpFromPersistedState)
    }

}
