import XCTest
import SwiftData
@testable import WATCHLIST

final class EpisodeProgressTests: XCTestCase {
    private func makeEpisode() throws -> TVEpisode {
        let json = """
        {
          "id": 101,
          "name": "Pilot",
          "overview": "The beginning",
          "episode_number": 1,
          "season_number": 2,
          "air_date": "2026-01-10",
          "runtime": 48,
          "still_path": null,
          "vote_average": 8.5
        }
        """
        return try JSONDecoder().decode(TVEpisode.self, from: Data(json.utf8))
    }

    func testStableIDUsesSeriesSeasonAndEpisodeNumbers() {
        XCTAssertEqual(
            EpisodeProgress.makeStableID(seriesID: 1396, seasonNumber: 2, episodeNumber: 1),
            "tv-1396-s2-e1"
        )
    }

    func testWatchedStateCanBeToggled() throws {
        let progress = EpisodeProgress(seriesID: 1396, episode: try makeEpisode())

        XCTAssertFalse(progress.isWatched)
        XCTAssertNil(progress.watchedAt)
        progress.setWatched(true)
        XCTAssertTrue(progress.isWatched)
        XCTAssertNotNil(progress.watchedAt)
        progress.setWatched(false)
        XCTAssertFalse(progress.isWatched)
        XCTAssertNil(progress.watchedAt)
    }

    func testSettingAlreadyWatchedEpisodePreservesOriginalViewingTimestamp() throws {
        let progress = EpisodeProgress(seriesID: 1396, episode: try makeEpisode(), isWatched: true)
        let originalWatchedAt = try XCTUnwrap(progress.watchedAt)
        let originalUpdatedAt = progress.dateUpdated

        progress.setWatched(true)

        XCTAssertEqual(progress.watchedAt, originalWatchedAt)
        XCTAssertEqual(progress.dateUpdated, originalUpdatedAt)
    }

    func testResettingEpisodeProgressDoesNotRemoveViewingHistory() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: EpisodeProgress.self,
            EpisodeWatchEvent.self,
            configurations: configuration
        )
        let context = ModelContext(container)
        let episode = try makeEpisode()
        let progress = EpisodeProgress(seriesID: 1396, episode: episode, isWatched: true)
        let watchedAt = try XCTUnwrap(progress.watchedAt)
        let event = EpisodeWatchEvent(
            seriesID: 1396,
            episode: episode,
            watchedAt: watchedAt
        )

        context.insert(progress)
        context.insert(event)
        try context.save()

        progress.setWatched(false)
        try context.save()

        let savedProgress = try context.fetch(FetchDescriptor<EpisodeProgress>())
        let savedEvents = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())
        XCTAssertEqual(savedProgress.count, 1)
        XCTAssertFalse(savedProgress[0].isWatched)
        XCTAssertNil(savedProgress[0].watchedAt)
        XCTAssertEqual(savedEvents.count, 1)
        XCTAssertEqual(savedEvents[0].episodeStableID, progress.stableID)
        XCTAssertEqual(savedEvents[0].watchedAt, watchedAt)
    }

    func testEpisodeProgressPersistsInMemory() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: EpisodeProgress.self,
            configurations: configuration
        )
        let context = ModelContext(container)
        let progress = EpisodeProgress(seriesID: 1396, episode: try makeEpisode(), isWatched: true)

        context.insert(progress)
        try context.save()

        let saved = try context.fetch(FetchDescriptor<EpisodeProgress>())
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.stableID, "tv-1396-s2-e1")
        XCTAssertTrue(saved.first?.isWatched == true)
        XCTAssertNotNil(saved.first?.watchedAt)
    }
}
