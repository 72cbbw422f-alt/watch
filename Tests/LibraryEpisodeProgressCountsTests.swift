import XCTest
@testable import WATCHLIST

final class LibraryEpisodeProgressCountsTests: XCTestCase {
    private func makeEpisode(seriesID: Int = 1396, season: Int = 1, number: Int = 1) -> TVEpisode {
        TVEpisode(
            id: number,
            name: "Episode \(number)",
            overview: "",
            episodeNumber: number,
            seasonNumber: season,
            airDate: "2026-01-01",
            runtime: 45,
            stillPath: nil,
            voteAverage: 0
        )
    }

    func testHistoryCountsEpisodeWhenNoCurrentProgressExists() {
        let event = EpisodeWatchEvent(seriesID: 1396, episode: makeEpisode())

        XCTAssertEqual(
            LibraryEpisodeProgressCounts.make(events: [event], progress: []),
            [1396: 1]
        )
    }

    func testExplicitUnwatchedProgressOverridesPreservedHistory() {
        let episode = makeEpisode()
        let event = EpisodeWatchEvent(seriesID: 1396, episode: episode)
        let progress = EpisodeProgress(seriesID: 1396, episode: episode, isWatched: false)

        XCTAssertTrue(
            LibraryEpisodeProgressCounts.make(events: [event], progress: [progress]).isEmpty
        )
    }

    func testWatchedProgressAndHistoryAreCountedOnlyOnce() {
        let episode = makeEpisode()
        let event = EpisodeWatchEvent(seriesID: 1396, episode: episode)
        let progress = EpisodeProgress(seriesID: 1396, episode: episode, isWatched: true)

        XCTAssertEqual(
            LibraryEpisodeProgressCounts.make(events: [event, event], progress: [progress]),
            [1396: 1]
        )
    }

    func testDuplicateProgressIdentifiersDoNotCrashOrDoubleCount() {
        let episode = makeEpisode()
        let firstProgress = EpisodeProgress(seriesID: 1396, episode: episode, isWatched: true)
        let duplicateProgress = EpisodeProgress(seriesID: 1396, episode: episode, isWatched: true)
        let event = EpisodeWatchEvent(seriesID: 1396, episode: episode)

        XCTAssertEqual(
            LibraryEpisodeProgressCounts.make(
                events: [event],
                progress: [firstProgress, duplicateProgress]
            ),
            [1396: 1]
        )
    }

    func testDifferentEpisodesAreCountedSeparatelyPerSeries() {
        let first = makeEpisode(number: 1)
        let second = makeEpisode(number: 2)
        let otherSeries = makeEpisode(seriesID:  tvSeriesID, number: 1)
        let events = [
            EpisodeWatchEvent(seriesID: 1396, episode: first),
            EpisodeWatchEvent(seriesID: 1396, episode: second),
            EpisodeWatchEvent(seriesID: tvSeriesID, episode: otherSeries)
        ]

        XCTAssertEqual(
            LibraryEpisodeProgressCounts.make(events: events, progress: []),
            [1396: 2, tvSeriesID: 1]
        )
    }

    private let tvSeriesID = 66732
}
