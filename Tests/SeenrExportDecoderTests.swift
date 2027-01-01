import XCTest
import SwiftData
@testable import WATCHLIST

final class SeenrExportDecoderTests: XCTestCase {
    func testDecodesSeenrVersionTwoTitlesEpisodesAndViewings() throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [{
            "tmdb_id": 125988, "title": "Silo", "year": 2023,
            "status": "watching", "rating": 8, "review": "Great",
            "favorite": true, "added_at": "2024-01-02T03:04:05Z",
            "started_at": "2024-01-03T03:04:05Z", "episodes_watched": 1
          }],
          "movies": [{
            "tmdb_id": 13, "title": "Forrest Gump", "year": 1994,
            "status": "completed", "rating": 10, "favorite": false,
            "watched_at": "1994-06-23T00:00:00Z", "watch_count": 2
          }],
          "episode_watches": [{
            "show_tmdb_id": 125988, "show_title": "Silo",
            "season": 1, "episode": 1, "episode_title": "Freedom Day",
            "episode_tmdb_id": 2964686, "air_date": "2023-05-04",
            "watched_at": null, "watch_count": 2,
            "dates": ["2023-05-05T00:00:00Z", "2023-05-06T00:00:00Z"]
          }],
          "viewings": [{
            "type": "episode",
            "work": {
              "type": "episode", "tmdb_id": 2964686,
              "show_tmdb_id": 125988, "season": 1, "episode": 1,
              "title": "Freedom Day", "show_title": "Silo"
            },
            "watched_at": "2023-05-05T00:00:00Z",
            "platform": "Apple TV+", "service": null, "memo": "Rewatch"
          }],
          "ratings": [{
            "type": "episode",
            "work": {"tmdb_id":2964686,"show_tmdb_id":125988,"season":1,"episode":1,"title":"Freedom Day"},
            "score": 8, "review": "Great episode", "is_spoiler": false,
            "created_at": "2023-05-06T00:00:00Z"
          }]
        }
        """
        let result = try SeenrExportDecoder.decode(Data(json.utf8))

        XCTAssertEqual(result.totalTitles, 2)
        XCTAssertEqual(result.shows.first?.status, "watching")
        XCTAssertEqual(result.shows.first?.rating, 8)
        XCTAssertEqual(result.shows.first?.favorite, true)
        XCTAssertEqual(result.movies.first?.watchCount, 2)
        XCTAssertEqual(result.episodes.first?.seriesID, 125988)
        XCTAssertEqual(result.episodes.first?.season, 1)
        XCTAssertEqual(result.episodes.first?.watchCount, 2)
        XCTAssertEqual(result.episodes.first?.dates.count, 2)
        XCTAssertEqual(result.viewings.first?.kind, "episode")
        XCTAssertEqual(result.viewings.first?.seriesID, 125988)
        XCTAssertEqual(result.viewings.first?.memo, "Rewatch")
        XCTAssertEqual(result.ratings.first?.score, 8)
        XCTAssertEqual(result.ratings.first?.review, "Great episode")
        XCTAssertTrue(result.warnings.isEmpty)
    }

    func testRejectsUnsupportedSeenrFormat() {
        let data = Data(#"{"format":"seenr-export/1"}"#.utf8)
        XCTAssertThrowsError(try SeenrExportDecoder.decode(data)) { error in
            XCTAssertTrue(error is SeenrExportError)
        }
    }

    func testDetectsSeenrFormatAfterLargeLeadingWhitespace() throws {
        let json = String(repeating: " ", count: 5_000)
            + #"{"shows":[],"format":"seenr-export/2","movies":[]}"#
        let data = Data(json.utf8)

        XCTAssertTrue(SeenrExportDecoder.isSeenrExport(data))
        XCTAssertEqual(try SeenrExportDecoder.decode(data).totalTitles, 0)
    }

    func testFormatDetectionRejectsOtherJSONAndUnsupportedSeenrVersion() {
        XCTAssertFalse(SeenrExportDecoder.isSeenrExport(Data(#"{"schemaVersion":1}"#.utf8)))
        XCTAssertFalse(SeenrExportDecoder.isSeenrExport(Data(#"{"format":"seenr-export/1"}"#.utf8)))
        XCTAssertFalse(SeenrExportDecoder.isSeenrExport(Data("not json".utf8)))
    }

    func testInvalidRecordsAreSkippedAndReported() throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [{"tmdb_id": 0, "title": "Invalid", "status": "watching"}],
          "movies": [],
          "episode_watches": [{"show_tmdb_id": 1, "season": 1, "episode": 0}],
          "viewings": [{"type": "movie", "work": {"tmdb_id": 10, "title": "No date"}}]
        }
        """
        let result = try SeenrExportDecoder.decode(Data(json.utf8))
        XCTAssertEqual(result.totalTitles, 0)
        XCTAssertTrue(result.episodes.isEmpty)
        XCTAssertTrue(result.viewings.isEmpty)
        XCTAssertEqual(result.warnings.count, 5)
    }

    func testRejectsBooleanAndFractionalIdentifiersAndEpisodeNumbers() throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [
            {"tmdb_id": true, "title": "Boolean ID", "status": "watching"},
            {"tmdb_id": 12.5, "title": "Fractional ID", "status": "watching"}
          ],
          "movies": [],
          "episode_watches": [
            {"show_tmdb_id": 125988, "season": 1, "episode": 1.5, "episode_title": "Invalid"},
            {"show_tmdb_id": 125988, "season": true, "episode": 2, "episode_title": "Invalid"}
          ],
          "viewings": [],
          "ratings": [{
            "type": "episode",
            "work": {"tmdb_id": 2964686, "show_tmdb_id": 125988, "season": 1, "episode": 1},
            "score": true
          }]
        }
        """
        let result = try SeenrExportDecoder.decode(Data(json.utf8))
        XCTAssertTrue(result.shows.isEmpty)
        XCTAssertTrue(result.episodes.isEmpty)
        XCTAssertTrue(result.ratings.isEmpty)
        XCTAssertTrue(result.warnings.contains { $0.contains("movie or TV records") })
        XCTAssertTrue(result.warnings.contains { $0.contains("episode records") })
        XCTAssertTrue(result.warnings.contains { $0.contains("rating records") })
    }

    @MainActor
    func testSeenrMergeIsAdditiveAndIdempotentAcrossBothHistorySources() async throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [{"tmdb_id":125988,"title":"Silo","year":2023,"status":"watching","rating":8,"favorite":true}],
          "movies": [{"tmdb_id":13,"title":"Forrest Gump","year":1994,"status":"completed","rating":10,"watch_count":4,"dates":["1994-06-23T00:00:00Z","2000-01-01T00:00:00Z"]}],
          "episode_watches": [{
            "show_tmdb_id":125988,"show_title":"Silo","season":1,"episode":1,
            "episode_title":"Freedom Day","episode_tmdb_id":2964686,
            "air_date":"2023-05-04","watched_at":"2023-05-07T00:00:00Z","watch_count":2,
            "dates":["2023-05-05T00:00:00Z","2023-05-06T00:00:00Z"]
          }],
          "viewings": [{
            "type":"episode",
            "work":{"type":"episode","tmdb_id":2964686,"show_tmdb_id":125988,"season":1,"episode":1,"title":"Freedom Day","show_title":"Silo"},
            "watched_at":"2023-05-05T00:00:00Z"
          },{
            "type":"movie",
            "work":{"type":"movie","tmdb_id":13,"title":"Forrest Gump"},
            "watched_at":"1994-06-23T00:00:00Z"
          }],
          "ratings": [{
            "type":"episode",
            "work":{"tmdb_id":2964686,"show_tmdb_id":125988,"season":1,"episode":1,"title":"Freedom Day"},
            "score":8,"review":"Great episode","is_spoiler":false,
            "created_at":"2023-05-06T00:00:00Z"
          }]
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self, CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)

        let preview = try await SeenrImportService.preview(payload, in: context)
        XCTAssertTrue(preview.warnings.contains { $0.contains("more viewings than saved dates") })
        XCTAssertEqual(preview.newTitles, 2)
        XCTAssertEqual(preview.newEpisodeStates, 1)
        XCTAssertEqual(preview.newEpisodeHistory, 3)
        XCTAssertEqual(preview.newMovieHistory, 2)
        XCTAssertEqual(preview.newImportedRatings, 1)

        let first = try await SeenrImportService.merge(payload, into: context)
        XCTAssertEqual(first.newTitles, preview.newTitles)
        XCTAssertEqual(first.newEpisodeStates, preview.newEpisodeStates)
        XCTAssertEqual(first.newEpisodeHistory, preview.newEpisodeHistory)
        XCTAssertEqual(first.newMovieHistory, preview.newMovieHistory)
        XCTAssertEqual(first.newImportedRatings, preview.newImportedRatings)
        XCTAssertEqual(first.warnings, preview.warnings)
        XCTAssertEqual(first.newTitles, 2)
        XCTAssertEqual(first.newEpisodeStates, 1)
        XCTAssertEqual(first.newEpisodeHistory, 3)
        XCTAssertEqual(first.newMovieHistory, 2)
        XCTAssertEqual(first.newImportedRatings, 1)

        let second = try await SeenrImportService.merge(payload, into: context)
        XCTAssertEqual(second.newTitles, 0)
        XCTAssertEqual(second.newEpisodeStates, 0)
        XCTAssertEqual(second.newEpisodeHistory, 0)
        XCTAssertEqual(second.newMovieHistory, 0)
        XCTAssertEqual(second.newImportedRatings, 0)

        XCTAssertEqual(try context.fetch(FetchDescriptor<LibraryEntry>()).count, 2)
        XCTAssertEqual(try context.fetch(FetchDescriptor<EpisodeProgress>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<EpisodeWatchEvent>()).count, 3)
        XCTAssertEqual(try context.fetch(FetchDescriptor<MovieWatchEvent>()).count, 2)
        XCTAssertEqual(try context.fetch(FetchDescriptor<ImportedWorkRating>()).count, 1)
    }

    @MainActor
    func testSeasonAndEpisodeRatingsWithoutDatesRemainDistinctAndIdempotent() async throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [{"tmdb_id":125988,"title":"Silo","year":2023,"status":"watching"}],
          "movies": [],
          "episode_watches": [],
          "viewings": [],
          "ratings": [
            {"type":"season","work":{"tmdb_id":125988,"show_tmdb_id":125988,"season":1,"title":"Silo"},"score":8},
            {"type":"episode","work":{"tmdb_id":2964686,"show_tmdb_id":125988,"season":1,"episode":1,"title":"Freedom Day"},"score":9},
            {"type":"episode","work":{"tmdb_id":2964687,"show_tmdb_id":125988,"season":1,"episode":2,"title":"The Janitor's Boy"},"score":7},
            {"type":"episode","work":{"tmdb_id":2964687,"show_tmdb_id":125988,"season":1,"episode":2,"title":"The Janitor's Boy"},"score":7}
          ]
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)

        let preview = try await SeenrImportService.preview(payload, in: context)
        XCTAssertEqual(preview.newImportedRatings, 3, "Duplicate rating rows must be counted once in the preview.")

        let first = try await SeenrImportService.merge(payload, into: context)
        XCTAssertEqual(first.newImportedRatings, preview.newImportedRatings)
        XCTAssertEqual(first.newImportedRatings, 3)
        let second = try await SeenrImportService.merge(payload, into: context)
        XCTAssertEqual(second.newImportedRatings, 0)

        let ratings = try context.fetch(FetchDescriptor<ImportedWorkRating>())
        XCTAssertEqual(ratings.count, 3)
        XCTAssertEqual(Set(ratings.map(\.stableID)).count, 3)
        XCTAssertTrue(ratings.allSatisfy { $0.seriesID == 125988 })
    }

    @MainActor
    func testSeenrMergePreservesExistingLocalTitlesProgressAndHistory() async throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [{"tmdb_id":125988,"title":"Seenr Silo title","year":2023,"status":"completed","rating":9,"favorite":true}],
          "movies": [{"tmdb_id":13,"title":"Seenr Forrest Gump","year":1994,"status":"completed"}],
          "episode_watches": [{
            "show_tmdb_id":125988,"show_title":"Silo","season":1,"episode":1,
            "episode_title":"Seenr episode title","episode_tmdb_id":2964686,
            "watched_at":"2023-05-06T00:00:00Z","watch_count":1,
            "dates":["2023-05-06T00:00:00Z"]
          }],
          "viewings": [{
            "type":"movie",
            "work":{"type":"movie","tmdb_id":13,"title":"Forrest Gump"},
            "watched_at":"1994-06-23T00:00:00Z"
          }],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)

        let originalDate = ISO8601DateFormatter().date(from: "2020-01-02T03:04:05Z")!
        let existingSeries = LibraryEntry(
            item: MediaItem(id: 125988, kind: .television, title: "My local Silo title", overview: "Local overview"),
            status: .wantToWatch
        )
        existingSeries.dateAdded = originalDate
        existingSeries.dateUpdated = originalDate
        existingSeries.isFavorite = false
        existingSeries.personalRating = 6
        existingSeries.personalNotes = "Local note"
        context.insert(existingSeries)

        let existingMovie = LibraryEntry(
            item: MediaItem(id: 13, kind: .movie, title: "My local Forrest Gump", overview: "Local movie overview"),
            status: .watching
        )
        existingMovie.personalRating = 7
        existingMovie.personalNotes = "My own movie note"
        context.insert(existingMovie)

        let localOnlyMovie = LibraryEntry(
            item: MediaItem(id: 999, kind: .movie, title: "Local-only film", overview: ""),
            status: .watching
        )
        context.insert(localOnlyMovie)

        let existingEpisode = TVEpisode(
            id: 2964686, name: "Local episode title", overview: "",
            episodeNumber: 1, seasonNumber: 1, airDate: nil,
            runtime: nil, stillPath: nil, voteAverage: 0
        )
        let existingProgress = EpisodeProgress(seriesID: 125988, episode: existingEpisode, isWatched: false)
        context.insert(existingProgress)

        let localEpisodeEvent = EpisodeWatchEvent(
            seriesID: 125988, episode: existingEpisode,
            watchedAt: originalDate, source: "manual"
        )
        let localMovieEvent = MovieWatchEvent(
            tmdbID: 999, title: "Local-only film",
            watchedAt: originalDate, source: "manual"
        )
        context.insert(localEpisodeEvent)
        context.insert(localMovieEvent)
        try context.save()

        _ = try await SeenrImportService.merge(payload, into: context)

        let titles = try context.fetch(FetchDescriptor<LibraryEntry>())
        XCTAssertEqual(titles.count, 3)
        XCTAssertTrue(titles.contains { $0.stableID == localOnlyMovie.stableID })
        XCTAssertEqual(existingMovie.title, "My local Forrest Gump")
        XCTAssertEqual(existingMovie.overview, "Local movie overview")
        XCTAssertEqual(existingMovie.status, .watching)
        XCTAssertEqual(existingMovie.personalRating, 7)
        XCTAssertEqual(existingMovie.personalNotes, "My own movie note")
        XCTAssertEqual(existingSeries.title, "My local Silo title")
        XCTAssertEqual(existingSeries.overview, "Local overview")
        XCTAssertEqual(existingSeries.status, .wantToWatch)
        XCTAssertEqual(existingSeries.dateAdded, originalDate)
        XCTAssertEqual(existingSeries.dateUpdated, originalDate)
        XCTAssertFalse(existingSeries.isFavorite)
        XCTAssertEqual(existingSeries.personalRating, 6)
        XCTAssertEqual(existingSeries.personalNotes, "Local note")

        let progress = try context.fetch(FetchDescriptor<EpisodeProgress>())
        XCTAssertEqual(progress.count, 1)
        XCTAssertFalse(existingProgress.isWatched)
        XCTAssertNil(existingProgress.watchedAt)
        XCTAssertEqual(existingProgress.stableID, EpisodeProgress.makeStableID(
            seriesID: 125988, seasonNumber: 1, episodeNumber: 1
        ))

        let episodeEvents = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())
        XCTAssertEqual(episodeEvents.count, 2)
        XCTAssertTrue(episodeEvents.contains { $0.id == localEpisodeEvent.id })
        XCTAssertEqual(localEpisodeEvent.sourceRawValue, "manual")

        let movieEvents = try context.fetch(FetchDescriptor<MovieWatchEvent>())
        XCTAssertEqual(movieEvents.count, 2)
        XCTAssertTrue(movieEvents.contains { $0.id == localMovieEvent.id })
        XCTAssertEqual(localMovieEvent.sourceRawValue, "manual")
    }

    @MainActor
    func testAddingImportedRatingModelOpensExistingLibraryStore() throws {
        let storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("watchlist-seenr-migration-\(UUID().uuidString).store")
        defer {
            try? FileManager.default.removeItem(at: storeURL)
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: storeURL.path + "-shm"))
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: storeURL.path + "-wal"))
        }

        let legacySchema = Schema([
            LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, PremiereReminder.self, CustomList.self, CustomListItem.self
        ])
        let legacyConfiguration = ModelConfiguration(
            "LegacyWatchlist", schema: legacySchema, url: storeURL,
            allowsSave: true, cloudKitDatabase: .none
        )
        do {
            let legacyContainer = try ModelContainer(for: legacySchema, configurations: [legacyConfiguration])
            let context = ModelContext(legacyContainer)
            let item = MediaItem(id: 13, kind: .movie, title: "Forrest Gump", overview: "Legacy overview")
            context.insert(LibraryEntry(item: item, status: .watched))

            let episode = TVEpisode(
                id: 2964686, name: "Freedom Day", overview: "",
                episodeNumber: 1, seasonNumber: 1, airDate: nil,
                runtime: nil, stillPath: nil, voteAverage: 0
            )
            context.insert(EpisodeProgress(seriesID: 125988, episode: episode, isWatched: true))
            context.insert(EpisodeWatchEvent(
                id: UUID(uuidString: "A1B2C3D4-1111-2222-3333-444455556666")!,
                seriesID: 125988, episodeID: episode.id,
                seasonNumber: episode.seasonNumber, episodeNumber: episode.episodeNumber,
                episodeTitle: episode.name, watchedAt: Date(timeIntervalSince1970: 1_700_000_000),
                source: "manual"
            ))
            context.insert(MovieWatchEvent(
                id: UUID(uuidString: "B1B2C3D4-1111-2222-3333-444455556666")!,
                tmdbID: 13, title: "Forrest Gump", posterPath: nil,
                watchedAt: Date(timeIntervalSince1970: 1_700_000_100), source: "manual"
            ))
            try context.save()
        }

        let currentSchema = Schema([
            LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self,
            PremiereReminder.self, CustomList.self, CustomListItem.self
        ])
        let currentConfiguration = ModelConfiguration(
            "CurrentWatchlist", schema: currentSchema, url: storeURL,
            allowsSave: true, cloudKitDatabase: .none
        )
        let currentContainer = try ModelContainer(for: currentSchema, configurations: [currentConfiguration])
        let currentContext = ModelContext(currentContainer)
        let migratedTitles = try currentContext.fetch(FetchDescriptor<LibraryEntry>())
        XCTAssertEqual(migratedTitles.count, 1)
        XCTAssertEqual(migratedTitles.first?.title, "Forrest Gump")
        XCTAssertEqual(migratedTitles.first?.overview, "Legacy overview")
        XCTAssertEqual(migratedTitles.first?.status, .watched)

        let migratedProgress = try currentContext.fetch(FetchDescriptor<EpisodeProgress>())
        XCTAssertEqual(migratedProgress.count, 1)
        XCTAssertEqual(migratedProgress.first?.stableID, EpisodeProgress.makeStableID(
            seriesID: 125988, seasonNumber: 1, episodeNumber: 1
        ))
        XCTAssertTrue(migratedProgress.first?.isWatched == true)

        let migratedEpisodeEvents = try currentContext.fetch(FetchDescriptor<EpisodeWatchEvent>())
        XCTAssertEqual(migratedEpisodeEvents.count, 1)
        XCTAssertEqual(migratedEpisodeEvents.first?.id, UUID(uuidString: "A1B2C3D4-1111-2222-3333-444455556666"))
        XCTAssertEqual(migratedEpisodeEvents.first?.sourceRawValue, "manual")

        let migratedMovieEvents = try currentContext.fetch(FetchDescriptor<MovieWatchEvent>())
        XCTAssertEqual(migratedMovieEvents.count, 1)
        XCTAssertEqual(migratedMovieEvents.first?.id, UUID(uuidString: "B1B2C3D4-1111-2222-3333-444455556666"))
        XCTAssertEqual(migratedMovieEvents.first?.sourceRawValue, "manual")

        XCTAssertTrue(try currentContext.fetch(FetchDescriptor<ImportedWorkRating>()).isEmpty)
    }

    @MainActor
    func testViewingDatesCountTowardWatchHistoryWarning() async throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [],
          "movies": [{
            "tmdb_id": 13, "title": "Forrest Gump", "year": 1994,
            "status": "completed", "watch_count": 2,
            "dates": ["1994-06-23T00:00:00Z"]
          }],
          "episode_watches": [{
            "show_tmdb_id": 125988, "show_title": "Silo",
            "season": 1, "episode": 1, "episode_title": "Freedom Day",
            "watch_count": 2, "dates": ["2023-05-05T00:00:00Z"]
          }],
          "viewings": [{
            "type": "movie",
            "work": {"type": "movie", "tmdb_id": 13, "title": "Forrest Gump"},
            "watched_at": "2000-01-01T00:00:00Z"
          }, {
            "type": "episode",
            "work": {
              "type": "episode", "tmdb_id": 2964686,
              "show_tmdb_id": 125988, "season": 1, "episode": 1,
              "title": "Freedom Day", "show_title": "Silo"
            },
            "watched_at": "2023-05-06T00:00:00Z"
          }],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let preview = try await SeenrImportService.preview(payload, in: ModelContext(container))

        XCTAssertFalse(preview.warnings.contains { $0.contains("antal visningar") })
    }


    @MainActor
    func testEpisodeProgressUsesLatestViewingDateWhenEpisodeRecordHasNoDates() async throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [{"tmdb_id":125988,"title":"Silo","year":2023,"status":"watching"}],
          "movies": [],
          "episode_watches": [{
            "show_tmdb_id":125988,"show_title":"Silo","season":1,"episode":1,
            "episode_title":"Freedom Day","episode_tmdb_id":2964686,
            "watch_count":2,"dates":[]
          }],
          "viewings": [{
            "type":"episode",
            "work":{"type":"episode","tmdb_id":2964686,"show_tmdb_id":125988,"season":1,"episode":1,"title":"Freedom Day"},
            "watched_at":"2023-05-05T00:00:00Z"
          },{
            "type":"episode",
            "work":{"type":"episode","tmdb_id":2964686,"show_tmdb_id":125988,"season":1,"episode":1,"title":"Freedom Day"},
            "watched_at":"2023-05-06T00:00:00Z"
          }],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)

        _ = try await SeenrImportService.merge(payload, into: context)

        let progress = try XCTUnwrap(context.fetch(FetchDescriptor<EpisodeProgress>()).first)
        XCTAssertEqual(progress.watchedAt, ISO8601DateFormatter().date(from: "2023-05-06T00:00:00Z"))
        XCTAssertEqual(try context.fetch(FetchDescriptor<EpisodeWatchEvent>()).count, 2)
    }


    func testSeenrPreviewWarningsDescribeUnsupportedSemanticRecords() throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [],
          "movies": [],
          "episode_watches": [],
          "viewings": [
            {
              "type": "episode",
              "work": {"type": "episode", "tmdb_id": 2964686, "title": "Freedom Day"},
              "watched_at": "2023-05-06T00:00:00Z"
            },
            {
              "type": "book",
              "work": {"type": "book", "tmdb_id": 42, "title": "A Book"},
              "watched_at": "2023-05-06T00:00:00Z"
            }
          ],
          "ratings": [
            {"type": "movie", "work": {"tmdb_id": 13, "title": "Forrest Gump"}, "score": 8},
            {"type": "episode", "work": {"tmdb_id": 2964686, "show_tmdb_id": 125988, "season": 1, "episode": 1}, "score": 12}
          ]
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))

        XCTAssertTrue(payload.warnings.contains { $0.contains("missing a show, season or episode ID") })
        XCTAssertTrue(payload.warnings.contains { $0.contains("unknown media type") })
        XCTAssertTrue(payload.warnings.contains { $0.contains("media type that Watchlist does not support") })
        XCTAssertTrue(payload.warnings.contains { $0.contains("outside the 0–10 range") })
    }


    @MainActor
    func testSeriesPlayCountDoesNotTriggerMissingViewingDatesWarning() async throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [{
            "tmdb_id": 125988, "title": "Silo", "status": "watching",
            "plays": 24
          }],
          "movies": [],
          "episode_watches": [],
          "viewings": [],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let preview = try await SeenrImportService.preview(payload, in: ModelContext(container))

        XCTAssertFalse(preview.warnings.contains { $0.contains("antal visningar") })
    }



    @MainActor
    func testEpisodeProgressUsesTMDBIDFromViewingWhenAggregateRecordOmitsIt() async throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [{"tmdb_id":125988,"title":"Silo","status":"watching"}],
          "movies": [],
          "episode_watches": [{
            "show_tmdb_id":125988,"show_title":"Silo","season":1,"episode":1,
            "episode_title":"Freedom Day","watch_count":1,"dates":["2023-05-05T00:00:00Z"]
          }],
          "viewings": [{
            "type":"episode",
            "work":{"type":"episode","tmdb_id":2964686,"show_tmdb_id":125988,"season":1,"episode":1,"title":"Freedom Day"},
            "watched_at":"2023-05-05T00:00:00Z"
          }],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)

        _ = try await SeenrImportService.merge(payload, into: context)

        let progress = try XCTUnwrap(context.fetch(FetchDescriptor<EpisodeProgress>()).first)
        XCTAssertEqual(progress.episodeID, 2964686)
    }



    @MainActor
    func testIncompleteSeasonAndEpisodeRatingCoordinatesAreWarnedAndSkipped() async throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [{"tmdb_id":125988,"title":"Silo","status":"watching"}],
          "movies": [],
          "episode_watches": [],
          "viewings": [],
          "ratings": [
            {"type":"season","work":{"tmdb_id":125988,"title":"Silo","season":1},"score":8},
            {"type":"episode","work":{"tmdb_id":2964686,"show_tmdb_id":125988,"title":"Freedom Day","episode":1},"score":9},
            {"type":"episode","work":{"tmdb_id":2964687,"show_tmdb_id":125988,"season":1,"episode":2,"title":"The Janitor's Boy"},"score":7}
          ]
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))
        XCTAssertTrue(payload.warnings.contains {
            $0.contains("season or episode ratings were missing a valid show, season or episode ID")
        })

        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)
        let preview = try await SeenrImportService.merge(payload, into: context)

        XCTAssertEqual(preview.newImportedRatings, 1)
        let ratings = try context.fetch(FetchDescriptor<ImportedWorkRating>())
        XCTAssertEqual(ratings.count, 1)
        XCTAssertEqual(ratings.first?.episodeNumber, 2)
    }


    @MainActor
    func testDroppedSeenrStatusMapsToAbortedLibraryStatus() async throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [
            {"tmdb_id": 155346, "title": "The Responder", "status": "dropped"}
          ],
          "movies": [],
          "episode_watches": [],
          "viewings": [],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)

        let preview = try await SeenrImportService.merge(payload, into: context)
        let entries = try context.fetch(FetchDescriptor<LibraryEntry>())

        XCTAssertEqual(preview.newTitles, 1)
        XCTAssertEqual(entries.first?.status, .dropped)
        XCTAssertEqual(entries.first?.status.title, "Dropped")
    }

    func testEpisodeViewingWithoutTitleUsesEpisodeCode() throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [],
          "movies": [],
          "episode_watches": [],
          "viewings": [{
            "type": "episode",
            "work": {
              "type": "episode",
              "tmdb_id": 3458177,
              "show_tmdb_id": 155346,
              "season": 1,
              "episode": 4,
              "title": null,
              "show_title": "The Responder",
              "year": 2022
            },
            "watched_at": "2022-02-01T00:00:00+00:00"
          }],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))

        XCTAssertEqual(payload.viewings.count, 1)
        XCTAssertEqual(payload.viewings.first?.title, "S1E4")
        XCTAssertEqual(payload.viewings.first?.seriesTitle, "The Responder")
    }

    func testEpisodeWithoutTitleKeepsProgressUsingEpisodeCode() throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [],
          "movies": [],
          "episode_watches": [{
            "show_tmdb_id": 210062,
            "show_title": "Border Control: Sweden",
            "season": 9,
            "episode": 1,
            "episode_title": null,
            "episode_tmdb_id": 7808744,
            "air_date": "2026-09-15",
            "watched_at": null,
            "watch_count": 1,
            "dates": []
          }],
          "viewings": [],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))

        XCTAssertEqual(payload.episodes.count, 1)
        XCTAssertEqual(payload.episodes.first?.title, "S9E1")
        XCTAssertFalse(payload.warnings.contains { $0.contains("avsnittsposter kunde inte läsas") })
    }

    func testCompletelyEmptyExportProducesClearWarning() throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [],
          "movies": [],
          "episode_watches": [],
          "viewings": [],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))

        XCTAssertTrue(payload.shows.isEmpty)
        XCTAssertTrue(payload.movies.isEmpty)
        XCTAssertTrue(payload.episodes.isEmpty)
        XCTAssertTrue(payload.viewings.isEmpty)
        XCTAssertTrue(payload.ratings.isEmpty)
        XCTAssertTrue(payload.warnings.contains {
            $0.contains("no importable movies, TV shows, episodes")
        })
    }

    func testMalformedSectionsProduceWarningsInsteadOfSilentEmptyLists() throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": "not-an-array",
          "movies": 42,
          "episode_watches": [null, 7],
          "viewings": [],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))

        XCTAssertTrue(payload.shows.isEmpty)
        XCTAssertTrue(payload.movies.isEmpty)
        XCTAssertTrue(payload.episodes.isEmpty)
        XCTAssertTrue(payload.warnings.contains { $0.contains("shows") && $0.contains("malformed") })
        XCTAssertTrue(payload.warnings.contains { $0.contains("movies") && $0.contains("malformed") })
        XCTAssertTrue(payload.warnings.contains { $0.contains("episode_watches") && $0.contains("did not contain objects") })
    }


    @MainActor
    func testSeenrMergeKeepsProgressAndPrefersValidEpisodeIDAcrossDuplicateRows() async throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [],
          "movies": [],
          "episode_watches": [
            {"show_tmdb_id":125988,"season":1,"episode":1,"episode_tmdb_id":-7},
            {"show_tmdb_id":125988,"season":1,"episode":2,"episode_tmdb_id":true},
            {"show_tmdb_id":125988,"season":1,"episode":3,"episode_tmdb_id":-7},
            {"show_tmdb_id":125988,"season":1,"episode":3,"episode_tmdb_id":2964688}
          ],
          "viewings": [],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)

        _ = try await SeenrImportService.merge(payload, into: context)
        let progress = try context.fetch(FetchDescriptor<EpisodeProgress>())
        let idsByEpisode = Dictionary(uniqueKeysWithValues: progress.map { ($0.episodeNumber, $0.episodeID) })

        XCTAssertEqual(progress.count, 3)
        XCTAssertEqual(idsByEpisode[1], 1, "Invalid optional IDs must fall back to the episode number.")
        XCTAssertEqual(idsByEpisode[2], 2, "Boolean optional IDs must not erase watched progress.")
        XCTAssertEqual(idsByEpisode[3], 2964688, "A valid ID in a duplicate row must win over an earlier invalid ID.")
        XCTAssertTrue(progress.allSatisfy(\.isWatched))
    }

    func testInvalidOptionalEpisodeTMDBIDFallsBackWithoutDroppingProgress() throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [],
          "movies": [],
          "episode_watches": [
            {"show_tmdb_id":125988,"season":1,"episode":1,"episode_tmdb_id":-7},
            {"show_tmdb_id":125988,"season":1,"episode":2,"episode_tmdb_id":true},
            {"show_tmdb_id":125988,"season":1,"episode":3,"episode_tmdb_id":2964686}
          ],
          "viewings": [],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))

        XCTAssertEqual(payload.episodes.count, 3)
        XCTAssertNil(payload.episodes[0].tmdbID)
        XCTAssertNil(payload.episodes[1].tmdbID)
        XCTAssertEqual(payload.episodes[2].tmdbID, 2964686)
    }


    @MainActor
    func testEpisodeViewingsWithInvalidOptionalIDsKeepProgressAndHistory() async throws {
        let json = """
        {
          "format": "seenr-export/2",
          "shows": [],
          "movies": [],
          "episode_watches": [{
            "show_tmdb_id": 125988,
            "show_title": "Silo",
            "season": 1,
            "episode": 1,
            "episode_title": "Episode One",
            "episode_tmdb_id": 2964686,
            "dates": ["2024-01-01T10:00:00Z"]
          }],
          "viewings": [
            {
              "type": "episode",
              "work": {"tmdb_id": -7, "show_tmdb_id": 125988, "season": 1, "episode": 1, "title": "Episode One"},
              "watched_at": "2024-01-01T10:00:00Z"
            },
            {
              "type": "episode",
              "work": {"tmdb_id": 9999999, "show_tmdb_id": 125988, "season": 1, "episode": 1, "title": "Conflicting viewing ID"},
              "watched_at": "2024-01-01T10:00:00Z"
            },
            {
              "type": "episode",
              "work": {"tmdb_id": true, "show_tmdb_id": 125988, "season": 1, "episode": 2, "title": "Episode Two"},
              "watched_at": "2024-01-02T10:00:00Z"
            }
          ],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))

        XCTAssertEqual(payload.viewings.count, 3)
        XCTAssertEqual(payload.viewings.map(\.tmdbID), [1, 9999999, 2])
        XCTAssertEqual(payload.viewings.map(\.hasValidTMDBID), [false, true, false])

        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)

        _ = try await SeenrImportService.merge(payload, into: context)
        let progress = try context.fetch(FetchDescriptor<EpisodeProgress>())
        let events = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())
        let idsByEpisode = Dictionary(uniqueKeysWithValues: progress.map { ($0.episodeNumber, $0.episodeID) })

        XCTAssertEqual(progress.count, 2)
        XCTAssertEqual(idsByEpisode[1], 2964686, "A viewing fallback must not replace a valid aggregate TMDB ID.")
        XCTAssertEqual(idsByEpisode[2], 2, "A viewing without a valid ID must still create progress using its episode number.")
        XCTAssertTrue(progress.allSatisfy(\.isWatched))
        XCTAssertEqual(events.count, 2)
        let eventIDsByEpisode = Dictionary(uniqueKeysWithValues: events.map { ($0.episodeNumber, $0.episodeID) })
        XCTAssertEqual(eventIDsByEpisode[1], 2964686, "A valid aggregate ID must also win in the merged watch history.")
        XCTAssertEqual(eventIDsByEpisode[2], 2, "History events must retain the safe episode-number fallback.")
    }


    @MainActor
    func testLargeSeenrImportCommitsInBatchesAndCanBeRepeatedSafely() async throws {
        let shows = (1...600).map { id in
            #"{"tmdb_id":\#(id + 200000),"title":"Series \#(id)","status":"watching"}"#
        }.joined(separator: ",")

        let json = """
        {
          "format": "seenr-export/2",
          "shows": [\(shows)],
          "movies": [],
          "episode_watches": [],
          "viewings": [],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))
        XCTAssertEqual(payload.shows.count, 600)

        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)

        let first = try await SeenrImportService.merge(payload, into: context)
        XCTAssertEqual(first.newTitles, 600)
        let saved = try context.fetch(FetchDescriptor<LibraryEntry>())
        XCTAssertEqual(saved.count, 600)
        XCTAssertTrue(saved.allSatisfy { $0.status == .watching })
        XCTAssertNotNil(saved.first { $0.tmdbID == 200001 })
        XCTAssertNotNil(saved.first { $0.tmdbID == 200600 })

        let second = try await SeenrImportService.merge(payload, into: context)
        XCTAssertEqual(second.newTitles, 0)
        XCTAssertEqual(try context.fetch(FetchDescriptor<LibraryEntry>()).count, 600)
    }

    @MainActor
    func testCancelledLargeSeenrImportCanResumeWithoutDuplicates() async throws {
        let movies = (1...300).map { id in
            #"{"tmdb_id":\#(id),"title":"Film \#(id)","status":"completed"}"#
        }.joined(separator: ",")

        let json = """
        {
          "format": "seenr-export/2",
          "shows": [],
          "movies": [\(movies)],
          "episode_watches": [],
          "viewings": [],
          "ratings": []
        }
        """
        let payload = try SeenrExportDecoder.decode(Data(json.utf8))
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)

        var cancellationObserved = false
        var importTask: Task<SeenrImportPreview, Error>?
        importTask = Task {
            try await SeenrImportService.merge(payload, into: context) { processed, _, _ in
                if processed >= 250 {
                    importTask?.cancel()
                }
            }
        }
        do {
            _ = try await importTask?.value
        } catch is CancellationError {
            cancellationObserved = true
        }

        XCTAssertTrue(cancellationObserved)
        XCTAssertEqual(try context.fetch(FetchDescriptor<LibraryEntry>()).count, 250)

        let resumed = try await SeenrImportService.merge(payload, into: context)
        XCTAssertEqual(resumed.newTitles, 50)
        XCTAssertEqual(try context.fetch(FetchDescriptor<LibraryEntry>()).count, 300)
        XCTAssertEqual(
            Set(try context.fetch(FetchDescriptor<LibraryEntry>()).map(\.stableID)).count,
            300
        )
    }

}
