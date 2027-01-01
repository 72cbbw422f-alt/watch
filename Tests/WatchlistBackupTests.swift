import XCTest
import SwiftData
@testable import WATCHLIST

final class WatchlistBackupTests: XCTestCase {
    func testJSONRoundTripPreservesPersonalLibraryData() throws {
        let item = MediaItem(
            id: 550,
            kind: .movie,
            title: "Fight Club",
            overview: "A test description",
            posterPath: "/poster.jpg",
            backdropPath: "/backdrop.jpg",
            releaseDate: "1999-10-15",
            voteAverage: 8.4
        )
        let entry = LibraryEntry(item: item, status: .watched)
        entry.isFavorite = true
        entry.personalRating = 9
        entry.personalNotes = "Se igen."
        let backup = WatchlistBackup(
            exportedAt: Date(timeIntervalSince1970: 1_700_000_000),
            library: [LibraryRecord(entry)],
            episodeProgress: [],
            episodeHistory: [],
            customLists: [],
            customListItems: [],
            premiereReminders: []
        )

        let data = try WatchlistBackupService.encode(backup)
        let decoded = try WatchlistBackupService.decode(data)

        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.library.count, 1)
        XCTAssertEqual(decoded.library.first?.stableID, "movie-550")
        XCTAssertEqual(decoded.library.first?.statusRawValue, LibraryStatus.watched.rawValue)
        XCTAssertEqual(decoded.library.first?.personalRating, 9)
        XCTAssertEqual(decoded.library.first?.personalNotes, "Se igen.")
        XCTAssertEqual(decoded.library.first?.isFavorite, true)
    }

    func testBackupServiceExportsAllLocalCollections() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self, MovieWatchEvent.self,
            ImportedWorkRating.self, CustomList.self, CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)
        let item = MediaItem(
            id: 550,
            kind: .movie,
            title: "Fight Club",
            overview: "A test description",
            posterPath: nil,
            backdropPath: nil,
            releaseDate: "1999-10-15",
            voteAverage: 8.4
        )
        context.insert(LibraryEntry(item: item))
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let movieEvent = MovieWatchEvent(tmdbID: 550, title: "Fight Club", watchedAt: timestamp)
        context.insert(movieEvent)

        let episode = TVEpisode(
            id: 101, name: "Pilot", overview: "", episodeNumber: 1,
            seasonNumber: 1, airDate: "2026-01-10", runtime: 45,
            stillPath: nil, voteAverage: 8
        )
        let progress = EpisodeProgress(seriesID: 1396, episode: episode, isWatched: true)
        progress.watchedAt = timestamp
        context.insert(progress)
        let episodeEvent = EpisodeWatchEvent(
            id: UUID(), seriesID: 1396, episodeID: 101, seasonNumber: 1,
            episodeNumber: 1, episodeTitle: "Pilot", watchedAt: timestamp, source: "manual"
        )
        context.insert(episodeEvent)

        let importedRating = ImportedWorkRating(
            stableID: "episode|101|1396|1|1|1700000000|9.5|Pilot|Great episode|false",
            kind: "episode", tmdbID: 101, seriesID: 1396, seasonNumber: 1,
            episodeNumber: 1, title: "Pilot", score: 9.5,
            review: "Great episode", isSpoiler: false, createdAt: timestamp
        )
        context.insert(importedRating)

        let list = CustomList(id: "list-favorites", name: "Favoriter",
            createdAt: timestamp, updatedAt: timestamp)
        context.insert(list)
        let membership = CustomListItem(listID: list.id, item: item)
        context.insert(membership)

        let reminder = PremiereReminder(
            stableID: "movie-550", tmdbID: 550, mediaKind: MediaKind.movie.rawValue,
            title: "Fight Club", premiereDate: Date(timeIntervalSince1970: 1_800_000_000),
            leadDays: 1, notificationID: "premiere-movie-550", dateCreated: timestamp
        )
        context.insert(reminder)
        try context.save()

        let backup = try WatchlistBackupService.makeBackup(from: context)
        let restored = try WatchlistBackupService.decode(WatchlistBackupService.encode(backup))

        XCTAssertEqual(restored.library.count, 1)
        XCTAssertEqual(restored.customLists.map(\.name), ["Favoriter"])
        XCTAssertEqual(restored.episodeProgress.map(\.stableID), [progress.stableID])
        XCTAssertEqual(restored.episodeHistory.map(\.id), [episodeEvent.id])
        XCTAssertEqual(restored.movieHistory?.count, 1)
        XCTAssertEqual(restored.movieHistory?.first?.id, movieEvent.id)
        XCTAssertEqual(restored.importedWorkRatings?.count, 1)
        XCTAssertEqual(restored.importedWorkRatings?.first?.stableID, importedRating.stableID)
        XCTAssertEqual(restored.importedWorkRatings?.first?.review, "Great episode")
        XCTAssertEqual(restored.customListItems.map(\.stableID), [membership.stableID])
        XCTAssertEqual(restored.premiereReminders.map(\.stableID), [reminder.stableID])
    }

    @MainActor
    func testBackupMergePreservesExistingPersonalDataAndAddsMissingRecords() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self, MovieWatchEvent.self,
            ImportedWorkRating.self, CustomList.self, CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)

        let matchingItem = MediaItem(
            id: 550, kind: .movie, title: "Local Fight Club", overview: "Local overview",
            posterPath: nil, backdropPath: nil, releaseDate: nil, voteAverage: 0
        )
        let matchingEntry = LibraryEntry(item: matchingItem, status: .watching)
        matchingEntry.isFavorite = true
        matchingEntry.personalRating = 9
        matchingEntry.personalNotes = "Behåll mina anteckningar"
        context.insert(matchingEntry)

        let localOnlyItem = MediaItem(
            id: 680, kind: .movie, title: "Local-only title", overview: "",
            posterPath: nil, backdropPath: nil, releaseDate: nil, voteAverage: 0
        )
        context.insert(LibraryEntry(item: localOnlyItem, status: .wantToWatch))
        try context.save()

        let importedEntry = LibraryEntry(
            item: MediaItem(
                id: 13, kind: .movie, title: "Forrest Gump", overview: "",
                posterPath: nil, backdropPath: nil, releaseDate: nil, voteAverage: 0
            ),
            status: .watched
        )
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let reminder = PremiereReminder(
            stableID: "movie-13", tmdbID: 13, mediaKind: MediaKind.movie.rawValue,
            title: "Forrest Gump", premiereDate: Date(timeIntervalSince1970: 1_900_000_000),
            leadDays: 1, notificationID: "premiere-movie-13", dateCreated: timestamp
        )
        let backup = WatchlistBackup(
            library: [LibraryRecord(matchingEntry), LibraryRecord(importedEntry)],
            episodeProgress: [], episodeHistory: [], customLists: [],
            customListItems: [], premiereReminders: [PremiereReminderRecord(reminder)]
        )

        let summary = try await WatchlistImportService.merge(backup, into: context)
        let savedEntries = try context.fetch(FetchDescriptor<LibraryEntry>())
        let savedByID = Dictionary(savedEntries.map { ($0.stableID, $0) }, uniquingKeysWith: { first, _ in first })
        let savedReminders = try context.fetch(FetchDescriptor<PremiereReminder>())

        XCTAssertEqual(summary.newLibraryItems, 1)
        XCTAssertEqual(savedEntries.count, 3)
        XCTAssertEqual(savedByID["movie-550"]?.title, "Local Fight Club")
        XCTAssertEqual(savedByID["movie-550"]?.statusRawValue, LibraryStatus.watching.rawValue)
        XCTAssertEqual(savedByID["movie-550"]?.isFavorite, true)
        XCTAssertEqual(savedByID["movie-550"]?.personalRating, 9)
        XCTAssertEqual(savedByID["movie-550"]?.personalNotes, "Behåll mina anteckningar")
        XCTAssertNotNil(savedByID["movie-680"])
        XCTAssertNotNil(savedByID["movie-13"])
        XCTAssertEqual(savedReminders.map(\.stableID), ["movie-13"])
    }


    @MainActor
    func testRestoredEpisodeProgressWithoutDerivedCacheRequestsProgressHydration() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self, MovieWatchEvent.self,
            ImportedWorkRating.self, CustomList.self, CustomListItem.self, PremiereReminder.self,
            CachedNextEpisode.self,
            configurations: configuration
        )
        let context = ModelContext(container)
        let item = MediaItem(
            id: 1396, kind: .television, title: "Breaking Bad", overview: "",
            posterPath: nil, backdropPath: nil, releaseDate: nil, voteAverage: 9
        )
        let entry = LibraryEntry(item: item, status: .watching)
        let episode = TVEpisode(
            id: 101, name: "Pilot", overview: "", episodeNumber: 1,
            seasonNumber: 1, airDate: "2026-01-10", runtime: nil,
            stillPath: nil, voteAverage: 8
        )
        let progress = EpisodeProgress(seriesID: 1396, episode: episode, isWatched: true)
        let backup = WatchlistBackup(
            library: [LibraryRecord(entry)],
            episodeProgress: [EpisodeProgressRecord(progress)],
            episodeHistory: [], customLists: [], customListItems: [],
            premiereReminders: []
        )

        _ = try await WatchlistImportService.merge(backup, into: context)

        XCTAssertEqual(try context.fetch(FetchDescriptor<EpisodeProgress>()).count, 1)
        XCTAssertTrue(try context.fetch(FetchDescriptor<CachedNextEpisode>()).isEmpty)
        XCTAssertTrue(
            ProgressQueueRefreshSelection.needsRefresh(
                refreshRemote: true,
                alreadyRefreshed: false,
                cachedEpisodeCount: 0,
                newestFetch: nil,
                now: Date(timeIntervalSince1970: 1_800_000_000),
                cacheLifetime: 12 * 60 * 60,
                missingCacheOnly: true
            )
        )
    }


    func testOlderSchemaV1BackupWithoutMovieHistoryStillDecodes() throws {
        let json = """
        {
          "schemaVersion": 1,
          "exportedAt": "2026-11-25T00:00:00Z",
          "library": [],
          "episodeProgress": [],
          "episodeHistory": [],
          "customLists": [],
          "customListItems": [],
          "premiereReminders": []
        }
        """.data(using: .utf8)!

        let backup = try WatchlistBackupService.decode(json)
        XCTAssertEqual(backup.schemaVersion, 1)
        XCTAssertTrue((backup.movieHistory ?? []).isEmpty)
        XCTAssertTrue((backup.importedWorkRatings ?? []).isEmpty)
    }

    func testRejectsInvalidLibraryIdentity() throws {
        let json = """
        {
          "schemaVersion": 1,
          "exportedAt": "2026-11-25T00:00:00Z",
          "library": [{
            "stableID": "",
            "tmdbID": 550,
            "mediaKind": "movie",
            "title": "Fight Club",
            "overview": "",
            "posterPath": null,
            "backdropPath": null,
            "releaseDate": null,
            "voteAverage": 0,
            "statusRawValue": "watched",
            "dateAdded": "2026-11-25T00:00:00Z",
            "dateUpdated": "2026-11-25T00:00:00Z",
            "isFavorite": false,
            "personalRating": null,
            "personalNotes": "",
            "episodeTotalCount": null,
            "nextEpisodeTitle": null,
            "nextEpisodeCode": null,
            "nextEpisodeAirDate": null
          }],
          "episodeProgress": [],
          "episodeHistory": [],
          "customLists": [],
          "customListItems": [],
          "premiereReminders": []
        }
        """.data(using: .utf8)!

        XCTAssertThrowsError(try WatchlistBackupService.decode(json))
    }

    func testRejectsLibraryStableIDThatDoesNotMatchTMDBIdentity() throws {
        let item = MediaItem(
            id: 550, kind: .movie, title: "Fight Club", overview: "",
            posterPath: nil, backdropPath: nil, releaseDate: nil, voteAverage: 0
        )
        let backup = WatchlistBackup(
            library: [LibraryRecord(LibraryEntry(item: item))],
            episodeProgress: [], episodeHistory: [], customLists: [],
            customListItems: [], premiereReminders: []
        )
        let validJSON = String(decoding: try WatchlistBackupService.encode(backup), as: UTF8.self)
        let invalidJSON = validJSON.replacingOccurrences(
            of: "movie-550",
            with: "movie-551"
        )

        XCTAssertNotEqual(validJSON, invalidJSON)
        XCTAssertThrowsError(try WatchlistBackupService.decode(Data(invalidJSON.utf8)))
    }

    func testRejectsPersonalRatingOutsideOneToTen() throws {
        let item = MediaItem(
            id: 550,
            kind: .movie,
            title: "Fight Club",
            overview: "",
            posterPath: nil,
            backdropPath: nil,
            releaseDate: nil,
            voteAverage: 0
        )
        let entry = LibraryEntry(item: item)
        entry.personalRating = 11
        let backup = WatchlistBackup(
            library: [LibraryRecord(entry)],
            episodeProgress: [],
            episodeHistory: [],
            customLists: [],
            customListItems: [],
            premiereReminders: []
        )

        XCTAssertThrowsError(try WatchlistBackupService.encode(backup))
    }

    func testRejectsCatalogueRatingOutsideZeroToTen() throws {
        let item = MediaItem(
            id: 550,
            kind: .movie,
            title: "Fight Club",
            overview: "",
            posterPath: nil,
            backdropPath: nil,
            releaseDate: nil,
            voteAverage: 10.1
        )
        let backup = WatchlistBackup(
            library: [LibraryRecord(LibraryEntry(item: item))],
            episodeProgress: [], episodeHistory: [], customLists: [],
            customListItems: [], premiereReminders: []
        )

        XCTAssertThrowsError(try WatchlistBackupService.encode(backup))
    }

    func testRejectsNegativeEpisodeTotalCount() throws {
        let item = MediaItem(
            id: 550,
            kind: .movie,
            title: "Fight Club",
            overview: "",
            posterPath: nil,
            backdropPath: nil,
            releaseDate: nil,
            voteAverage: 8
        )
        let entry = LibraryEntry(item: item)
        entry.episodeTotalCount = -1
        let backup = WatchlistBackup(
            library: [LibraryRecord(entry)],
            episodeProgress: [], episodeHistory: [], customLists: [],
            customListItems: [], premiereReminders: []
        )

        XCTAssertThrowsError(try WatchlistBackupService.encode(backup))
    }

    func testRejectsDuplicateEpisodeHistoryEventIDs() throws {
        let eventID = UUID()
        let first = EpisodeWatchEvent(
            id: eventID,
            seriesID: 1396,
            episodeID: 101,
            seasonNumber: 1,
            episodeNumber: 1,
            episodeTitle: "Pilot",
            watchedAt: Date(timeIntervalSince1970: 1_700_000_000),
            source: "manual"
        )
        let second = EpisodeWatchEvent(
            id: eventID,
            seriesID: 1396,
            episodeID: 101,
            seasonNumber: 1,
            episodeNumber: 1,
            episodeTitle: "Pilot",
            watchedAt: Date(timeIntervalSince1970: 1_700_000_100),
            source: "manual"
        )
        let backup = WatchlistBackup(
            library: [], episodeProgress: [],
            episodeHistory: [EpisodeHistoryRecord(first), EpisodeHistoryRecord(second)],
            customLists: [], customListItems: [], premiereReminders: []
        )

        XCTAssertThrowsError(try WatchlistBackupService.encode(backup))
    }

    func testRejectsInvalidEpisodeHistoryIdentity() throws {
        let event = EpisodeWatchEvent(
            id: UUID(),
            seriesID: 0,
            episodeID: 101,
            seasonNumber: 1,
            episodeNumber: 1,
            episodeTitle: "Pilot",
            watchedAt: Date(timeIntervalSince1970: 1_700_000_000),
            source: "manual"
        )
        let backup = WatchlistBackup(
            library: [], episodeProgress: [],
            episodeHistory: [EpisodeHistoryRecord(event)],
            customLists: [], customListItems: [], premiereReminders: []
        )

        XCTAssertThrowsError(try WatchlistBackupService.encode(backup))
    }

    func testRejectsReminderStableIDThatDoesNotMatchTMDBIdentity() throws {
        let reminder = PremiereReminder(
            stableID: "movie-550",
            tmdbID: 550,
            mediaKind: MediaKind.movie.rawValue,
            title: "Fight Club",
            premiereDate: Date(timeIntervalSince1970: 1_800_000_000),
            leadDays: 1,
            notificationID: "premiere-movie-550",
            dateCreated: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let backup = WatchlistBackup(
            library: [], episodeProgress: [], episodeHistory: [],
            customLists: [], customListItems: [],
            premiereReminders: [PremiereReminderRecord(reminder)]
        )
        let validJSON = String(decoding: try WatchlistBackupService.encode(backup), as: UTF8.self)
        let invalidJSON = validJSON.replacingOccurrences(
            of: "movie-550",
            with: "movie-551"
        )

        XCTAssertNotEqual(validJSON, invalidJSON)
        XCTAssertThrowsError(try WatchlistBackupService.decode(Data(invalidJSON.utf8)))
    }

    func testRejectsReminderNotificationIDThatDoesNotMatchStableIdentity() throws {
        let reminder = PremiereReminder(
            stableID: "movie-550",
            tmdbID: 550,
            mediaKind: MediaKind.movie.rawValue,
            title: "Fight Club",
            premiereDate: Date(timeIntervalSince1970: 1_800_000_000),
            leadDays: 1,
            notificationID: "premiere-movie-550",
            dateCreated: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let backup = WatchlistBackup(
            library: [], episodeProgress: [], episodeHistory: [],
            customLists: [], customListItems: [],
            premiereReminders: [PremiereReminderRecord(reminder)]
        )
        let validJSON = String(decoding: try WatchlistBackupService.encode(backup), as: UTF8.self)
        let invalidJSON = validJSON.replacingOccurrences(
            of: "premiere-movie-550",
            with: "premiere-movie-551"
        )

        XCTAssertNotEqual(validJSON, invalidJSON)
        XCTAssertThrowsError(try WatchlistBackupService.decode(Data(invalidJSON.utf8)))
    }

    func testRejectsCustomListMembershipWithMismatchedStableIdentity() throws {
        let list = CustomList(id: "list-1", name: "Favoriter",
            createdAt: .now, updatedAt: .now)
        let movie = MediaItem(
            id: 550, kind: .movie, title: "Fight Club", overview: "",
            posterPath: nil, backdropPath: nil, releaseDate: nil, voteAverage: 0
        )
        let membership = CustomListItem(listID: list.id, item: movie)
        let backup = WatchlistBackup(
            library: [],
            episodeProgress: [],
            episodeHistory: [],
            customLists: [CustomListRecord(list)],
            customListItems: [CustomListItemRecord(membership)],
            premiereReminders: []
        )
        let validJSON = String(decoding: try WatchlistBackupService.encode(backup), as: UTF8.self)
        let invalidJSON = validJSON.replacingOccurrences(
            of: "list-1::movie-550",
            with: "list-1::movie-551"
        )

        XCTAssertNotEqual(validJSON, invalidJSON)
        XCTAssertThrowsError(try WatchlistBackupService.decode(Data(invalidJSON.utf8)))
    }

    func testRejectsUnknownMediaKindAndStatus() throws {
        let item = MediaItem(
            id: 550,
            kind: .movie,
            title: "Fight Club",
            overview: "",
            posterPath: nil,
            backdropPath: nil,
            releaseDate: nil,
            voteAverage: 0
        )
        let backup = WatchlistBackup(
            library: [LibraryRecord(LibraryEntry(item: item))],
            episodeProgress: [],
            episodeHistory: [],
            customLists: [],
            customListItems: [],
            premiereReminders: []
        )
        let validJSON = String(decoding: try WatchlistBackupService.encode(backup), as: UTF8.self)
        let invalidJSON = validJSON.replacingOccurrences(of: "\"mediaKind\" : \"movie\"", with: "\"mediaKind\" : \"unknown-kind\"")
        XCTAssertNotEqual(validJSON, invalidJSON)
        XCTAssertThrowsError(try WatchlistBackupService.decode(Data(invalidJSON.utf8)))
    }

    func testRejectsUnsupportedPremiereReminderLeadTime() throws {
        let reminder = PremiereReminder(
            stableID: "movie-550",
            tmdbID: 550,
            mediaKind: MediaKind.movie.rawValue,
            title: "Fight Club",
            premiereDate: Date(timeIntervalSince1970: 1_800_000_000),
            leadDays: 3,
            notificationID: "premiere-movie-550",
            dateCreated: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let backup = WatchlistBackup(
            library: [], episodeProgress: [], episodeHistory: [],
            customLists: [], customListItems: [],
            premiereReminders: [PremiereReminderRecord(reminder)]
        )

        XCTAssertThrowsError(try WatchlistBackupService.encode(backup))
    }

    func testRejectsImportedRatingOutsideZeroToTen() throws {
        let rating = ImportedWorkRating(
            stableID: "episode|101|1396|1|1|1700000000|11|Pilot||false",
            kind: "episode",
            tmdbID: 101,
            seriesID: 1396,
            seasonNumber: 1,
            episodeNumber: 1,
            title: "Pilot",
            score: 11,
            review: nil,
            isSpoiler: false,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let backup = WatchlistBackup(
            library: [],
            episodeProgress: [],
            episodeHistory: [],
            importedWorkRatings: [ImportedWorkRatingRecord(rating)],
            customLists: [],
            customListItems: [],
            premiereReminders: []
        )

        XCTAssertThrowsError(try WatchlistBackupService.encode(backup))
    }

    func testRejectsDuplicatePremiereReminderIdentities() throws {
        let reminder = PremiereReminder(
            stableID: "movie-550",
            tmdbID: 550,
            mediaKind: MediaKind.movie.rawValue,
            title: "Fight Club",
            premiereDate: Date(timeIntervalSince1970: 1_800_000_000),
            leadDays: 1,
            notificationID: "premiere-movie-550",
            dateCreated: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let record = PremiereReminderRecord(reminder)
        let backup = WatchlistBackup(
            library: [],
            episodeProgress: [],
            episodeHistory: [],
            customLists: [],
            customListItems: [],
            premiereReminders: [record, record]
        )

        XCTAssertThrowsError(try WatchlistBackupService.encode(backup))
    }


    func testRejectsCanonicalAndLegacyLibraryIdentityDuplicates() throws {
        let item = MediaItem(
            id: 1396, kind: .television, title: "Breaking Bad", overview: "",
            posterPath: nil, backdropPath: nil, releaseDate: nil, voteAverage: 9
        )
        let canonical = LibraryEntry(item: item)
        let legacy = LibraryEntry(item: item)
        legacy.stableID = "tv-1396"
        legacy.mediaKind = "tv"
        let backup = WatchlistBackup(
            library: [LibraryRecord(canonical), LibraryRecord(legacy)],
            episodeProgress: [], episodeHistory: [], customLists: [],
            customListItems: [], premiereReminders: []
        )

        XCTAssertThrowsError(try WatchlistBackupService.encode(backup))
    }

    func testRejectsCanonicalAndLegacyCustomListIdentityDuplicates() throws {
        let list = CustomList(id: "list-series", name: "Serier",
            createdAt: .now, updatedAt: .now)
        let item = MediaItem(
            id: 1396, kind: .television, title: "Breaking Bad", overview: "",
            posterPath: nil, backdropPath: nil, releaseDate: nil, voteAverage: 9
        )
        let canonical = CustomListItem(listID: list.id, item: item)
        let legacy = CustomListItem(listID: list.id, item: item)
        legacy.stableID = "\(list.id)::tv-1396"
        legacy.mediaStableID = "tv-1396"
        legacy.mediaKind = "tv"
        let backup = WatchlistBackup(
            library: [], episodeProgress: [], episodeHistory: [],
            customLists: [CustomListRecord(list)],
            customListItems: [CustomListItemRecord(canonical), CustomListItemRecord(legacy)],
            premiereReminders: []
        )

        XCTAssertThrowsError(try WatchlistBackupService.encode(backup))
    }

    func testRejectsCanonicalAndLegacyPremiereReminderIdentityDuplicates() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let canonical = PremiereReminder(
            stableID: "television-1396", tmdbID: 1396,
            mediaKind: MediaKind.television.rawValue, title: "Breaking Bad",
            premiereDate: date, leadDays: 1,
            notificationID: "premiere-television-1396", dateCreated: date
        )
        let legacy = PremiereReminder(
            stableID: "tv-1396", tmdbID: 1396, mediaKind: "tv",
            title: "Breaking Bad", premiereDate: date, leadDays: 1,
            notificationID: "premiere-tv-1396", dateCreated: date
        )
        let backup = WatchlistBackup(
            library: [], episodeProgress: [], episodeHistory: [],
            customLists: [], customListItems: [],
            premiereReminders: [PremiereReminderRecord(canonical), PremiereReminderRecord(legacy)]
        )

        XCTAssertThrowsError(try WatchlistBackupService.encode(backup))
    }

}
