import XCTest
import SwiftData
import CryptoKit
@testable import WATCHLIST

@MainActor
final class WatchlistPersistenceTests: XCTestCase {
    private struct MigrationVerificationRecord: Codable {
        let id: String
        let value: String
    }

    func testMigrationVerificationAcceptsExactMatchingRecords() throws {
        let expected = [
            MigrationVerificationRecord(id: "one", value: "A"),
            MigrationVerificationRecord(id: "two", value: "B")
        ]
        XCTAssertTrue(try LegacyWatchlistMigrationService.recordsMatch(expected, expected, key: \.id))
    }

    func testMigrationVerificationRejectsExtraDestinationRecords() throws {
        let expected = [MigrationVerificationRecord(id: "one", value: "A")]
        let actual = expected + [MigrationVerificationRecord(id: "extra", value: "B")]
        XCTAssertFalse(try LegacyWatchlistMigrationService.recordsMatch(expected, actual, key: \.id))
    }

    func testMigrationVerificationRejectsDuplicateDestinationIDs() throws {
        let expected = [
            MigrationVerificationRecord(id: "one", value: "A"),
            MigrationVerificationRecord(id: "two", value: "B")
        ]
        let actual = [
            MigrationVerificationRecord(id: "one", value: "A"),
            MigrationVerificationRecord(id: "one", value: "B")
        ]
        XCTAssertFalse(try LegacyWatchlistMigrationService.recordsMatch(expected, actual, key: \.id))
    }

    func testMigrationVerificationRejectsChangedRecordWithMatchingID() throws {
        let expected = [MigrationVerificationRecord(id: "one", value: "Original")]
        let actual = [MigrationVerificationRecord(id: "one", value: "Changed")]
        XCTAssertFalse(try LegacyWatchlistMigrationService.recordsMatch(expected, actual, key: \.id))
    }

    private func temporarySupportDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("watchlist-persistence-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func writeSample(to directory: URL) throws {
        let container = try WatchlistPersistence.makeContainer(applicationSupportDirectory: directory)
        let context = ModelContext(container)
        let item = MediaItem(
            id: 550,
            kind: .movie,
            title: "Fight Club",
            overview: "Persistence test",
            posterPath: nil,
            backdropPath: nil,
            releaseDate: "1999-10-15",
            voteAverage: 8.4
        )
        context.insert(LibraryEntry(item: item, status: .watched))
        try context.save()
    }

    func testLegacyReaderRejectsMissingStoreWithoutCreatingFiles() throws {
        let directory = try temporarySupportDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let missingURL = directory.appendingPathComponent("missing-default.store")

        XCTAssertThrowsError(try LegacyWatchlistStoreReader.makeBackup(from: missingURL)) { error in
            guard case LegacyWatchlistStoreReader.ReaderError.missingStore(let reportedURL) = error else {
                return XCTFail("Fel typ av fel: \\(error)")
            }
            XCTAssertEqual(reportedURL.standardizedFileURL, missingURL.standardizedFileURL)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: missingURL.path))
        XCTAssertEqual(
            (try FileManager.default.contentsOfDirectory(atPath: directory.path)).count,
            0,
            "Läsaren får inte skapa katalog- eller databasfiler."
        )
    }

    func testStoreUsesDedicatedWatchlistDirectoryAndFilename() throws {
        let directory = try temporarySupportDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let container = try WatchlistPersistence.makeContainer(applicationSupportDirectory: directory)
        let expectedURL = directory
            .appendingPathComponent(WatchlistPersistence.storeDirectoryName, isDirectory: true)
            .appendingPathComponent(WatchlistPersistence.storeFileName)

        XCTAssertEqual(container.configurations.count, 1)
        XCTAssertEqual(container.configurations.first?.url.standardizedFileURL, expectedURL.standardizedFileURL)
    }

    func testLegacyDefaultStoreBlocksCreationOfAnEmptyPrivateStore() throws {
        let directory = try temporarySupportDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let legacyURL = directory.appendingPathComponent(WatchlistPersistence.legacyDefaultStoreFileName)
        try Data("legacy database placeholder".utf8).write(to: legacyURL)

        XCTAssertThrowsError(try WatchlistPersistence.makeContainer(applicationSupportDirectory: directory)) { error in
            guard case WatchlistPersistence.PersistenceStartupError.legacyStoreRequiresMigration(let detectedURL) = error else {
                return XCTFail("Fel typ av fel: \(error)")
            }
            XCTAssertEqual(detectedURL.standardizedFileURL, legacyURL.standardizedFileURL)
        }

        let privateStoreURL = directory
            .appendingPathComponent(WatchlistPersistence.storeDirectoryName, isDirectory: true)
            .appendingPathComponent(WatchlistPersistence.storeFileName)
        XCTAssertFalse(FileManager.default.fileExists(atPath: privateStoreURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: legacyURL.path))
    }

    func testLegacyStoreStillBlocksWhenPrivateStoreExistsUntilMigrationMarkerIsWritten() throws {
        let directory = try temporarySupportDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        // Simulate an interrupted migration: the destination store exists,
        // but the legacy source is still present and no verified marker exists.
        _ = try WatchlistPersistence.makeContainer(applicationSupportDirectory: directory)
        let legacyURL = directory.appendingPathComponent(WatchlistPersistence.legacyDefaultStoreFileName)
        try Data("legacy database placeholder".utf8).write(to: legacyURL)

        XCTAssertThrowsError(try WatchlistPersistence.makeContainer(applicationSupportDirectory: directory)) { error in
            guard case WatchlistPersistence.PersistenceStartupError.legacyStoreRequiresMigration(let detectedURL) = error else {
                return XCTFail("Fel typ av fel: \\(error)")
            }
            XCTAssertEqual(detectedURL.standardizedFileURL, legacyURL.standardizedFileURL)
        }

        try WatchlistPersistence.markMigrationComplete(
            applicationSupportDirectory: directory,
            sourceSHA256: SHA256.hash(data: try Data(contentsOf: legacyURL)).map { String(format: "%02x", $0) }.joined()
        )
        XCTAssertNoThrow(try WatchlistPersistence.makeContainer(applicationSupportDirectory: directory))
        XCTAssertTrue(FileManager.default.fileExists(atPath: legacyURL.path), "Legacydatabasen ska lämnas orörd.")
    }

    func testSavedLibraryEntrySurvivesContainerRecreation() throws {
        let directory = try temporarySupportDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        try writeSample(to: directory)

        let reopenedContainer = try WatchlistPersistence.makeContainer(applicationSupportDirectory: directory)
        let context = ModelContext(reopenedContainer)
        let entries = try context.fetch(FetchDescriptor<LibraryEntry>())

        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.tmdbID, 550)
        XCTAssertEqual(entries.first?.title, "Fight Club")
        XCTAssertEqual(entries.first?.status.rawValue, LibraryStatus.watched.rawValue)
    }

    func testLibraryStatusAndCustomListSurviveContainerRecreation() throws {
        let directory = try temporarySupportDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let container = try WatchlistPersistence.makeContainer(applicationSupportDirectory: directory)
        let context = ModelContext(container)
        let series = MediaItem(
            id: 1396,
            kind: .television,
            title: "Breaking Bad",
            overview: "Persistence test series",
            releaseDate: "2008-01-20",
            voteAverage: 9.5
        )
        let entry = LibraryEntry(item: series, status: .watching)
        entry.isFavorite = true
        entry.personalRating = 10
        entry.personalNotes = "Testanteckning"
        context.insert(entry)

        let customList = CustomList(name: "Testlista")
        context.insert(customList)
        context.insert(CustomListItem(listID: customList.id, item: series))
        try context.save()

        let reopenedContainer = try WatchlistPersistence.makeContainer(applicationSupportDirectory: directory)
        let reopenedContext = ModelContext(reopenedContainer)
        let entries = try reopenedContext.fetch(FetchDescriptor<LibraryEntry>())
        let lists = try reopenedContext.fetch(FetchDescriptor<CustomList>())
        let listItems = try reopenedContext.fetch(FetchDescriptor<CustomListItem>())

        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.status, .watching)
        XCTAssertEqual(entries.first?.isFavorite, true)
        XCTAssertEqual(entries.first?.personalRating, 10)
        XCTAssertEqual(entries.first?.personalNotes, "Testanteckning")
        XCTAssertEqual(lists.count, 1)
        XCTAssertEqual(lists.first?.name, "Testlista")
        XCTAssertEqual(listItems.count, 1)
        XCTAssertEqual(listItems.first?.title, "Breaking Bad")
        XCTAssertEqual(listItems.first?.mediaKind, MediaKind.television.rawValue)
        XCTAssertEqual(listItems.first?.listID, lists.first?.id)
    }

    func testSeparateSupportDirectoriesProduceSeparateStores() throws {
        let firstDirectory = try temporarySupportDirectory()
        let secondDirectory = try temporarySupportDirectory()
        defer {
            try? FileManager.default.removeItem(at: firstDirectory)
            try? FileManager.default.removeItem(at: secondDirectory)
        }

        try writeSample(to: firstDirectory)

        let secondContainer = try WatchlistPersistence.makeContainer(applicationSupportDirectory: secondDirectory)
        let secondContext = ModelContext(secondContainer)
        let secondEntries = try secondContext.fetch(FetchDescriptor<LibraryEntry>())

        XCTAssertTrue(secondEntries.isEmpty)
    }

    func testCachedEpisodesSurviveContainerRecreation() throws {
        let directory = try temporarySupportDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let container = try WatchlistPersistence.makeContainer(applicationSupportDirectory: directory)
        let context = ModelContext(container)
        let first = TVEpisode(
            id: 9001,
            name: "Pilot",
            overview: "First episode",
            episodeNumber: 1,
            seasonNumber: 1,
            airDate: "2026-01-01",
            runtime: 48,
            stillPath: nil,
            voteAverage: 7.8
        )
        let second = TVEpisode(
            id: 9002,
            name: "The Second",
            overview: "Second episode",
            episodeNumber: 2,
            seasonNumber: 1,
            airDate: "2026-01-08",
            runtime: 51,
            stillPath: "/episode-still.jpg",
            voteAverage: 8.1
        )
        context.insert(CachedNextEpisode(seriesID: 1396, episode: first))
        context.insert(CachedNextEpisode(seriesID: 1396, episode: second))
        try context.save()

        let reopenedContainer = try WatchlistPersistence.makeContainer(applicationSupportDirectory: directory)
        let reopenedContext = ModelContext(reopenedContainer)
        let cached = try reopenedContext.fetch(FetchDescriptor<CachedNextEpisode>(
            sortBy: [SortDescriptor(\CachedNextEpisode.seasonNumber), SortDescriptor(\CachedNextEpisode.episodeNumber)]
        ))

        XCTAssertEqual(cached.count, 2)
        XCTAssertEqual(cached.map(\.stableID), [
            EpisodeProgress.makeStableID(seriesID: 1396, seasonNumber: 1, episodeNumber: 1),
            EpisodeProgress.makeStableID(seriesID: 1396, seasonNumber: 1, episodeNumber: 2)
        ])
        XCTAssertEqual(cached[0].episode.name, "Pilot")
        XCTAssertEqual(cached[1].episode.id, 9002)
        XCTAssertEqual(cached[1].episode.stillPath, "/episode-still.jpg")
    }

    func testLegacySchemaStoreCanBeOpenedReadOnlyExportedAndRestored() async throws {
        let directory = try temporarySupportDirectory()
        // SwiftData/SQLite may keep transient file descriptors alive briefly
        // after container teardown. Keep this isolated fixture on disk until
        // the simulator test process exits instead of unlinking live DB/WAL files.

        let legacyURL = directory.appendingPathComponent(WatchlistPersistence.legacyDefaultStoreFileName)
        let legacySchema = Schema([
            LibraryEntry.self,
            EpisodeProgress.self,
            EpisodeWatchEvent.self,
            MovieWatchEvent.self,
            ImportedWorkRating.self,
            CustomList.self,
            CustomListItem.self,
            PremiereReminder.self
        ])

        // Simulate the previous app's eight-model schema and default.store location.
        do {
            // Match SwiftData's implicit default configuration used by the
            // previous app's .modelContainer(for:) setup: no custom store name.
            let writeConfiguration = ModelConfiguration(
                schema: legacySchema,
                url: legacyURL,
                allowsSave: true,
                cloudKitDatabase: .none
            )
            var legacyContainer: ModelContainer? = try ModelContainer(
                for: legacySchema,
                configurations: [writeConfiguration]
            )
            var legacyContext: ModelContext? = legacyContainer.map(ModelContext.init)
            let context = try XCTUnwrap(legacyContext)
            let item = MediaItem(
                id: 550,
                kind: .movie,
                title: "Fight Club",
                overview: "Legacy record",
                posterPath: "/fight-club.jpg",
                backdropPath: nil,
                releaseDate: "1999-10-15",
                voteAverage: 8.4
            )
            let entry = LibraryEntry(item: item, status: .watched)
            entry.isFavorite = true
            entry.personalRating = 9
            entry.personalNotes = "Ska bevaras vid migrering."
            context.insert(entry)

            let viewedAt = Date(timeIntervalSince1970: 1_700_000_000)
            let episode = TVEpisode(
                id: 101, name: "Pilot", overview: "Legacy episode", episodeNumber: 1,
                seasonNumber: 1, airDate: "2020-01-01", runtime: 45,
                stillPath: nil, voteAverage: 8.2
            )
            let progress = EpisodeProgress(seriesID: 1396, episode: episode, isWatched: true)
            progress.watchedAt = viewedAt
            progress.dateUpdated = viewedAt
            context.insert(progress)
            context.insert(EpisodeWatchEvent(
                id: UUID(), seriesID: 1396, episodeID: 101, seasonNumber: 1,
                episodeNumber: 1, episodeTitle: "Pilot", watchedAt: viewedAt, source: "manual"
            ))
            context.insert(MovieWatchEvent(
                id: UUID(), tmdbID: 550, title: "Fight Club", posterPath: "/fight-club.jpg",
                watchedAt: viewedAt, source: "manual"
            ))
            context.insert(ImportedWorkRating(
                stableID: "episode|101|1396|1|1|1700000000|9.5|Pilot|Great|false",
                kind: "episode", tmdbID: 101, seriesID: 1396, seasonNumber: 1,
                episodeNumber: 1, title: "Pilot", score: 9.5, review: "Great",
                isSpoiler: false, createdAt: viewedAt
            ))
            let list = CustomList(id: "legacy-list", name: "Favoriter", createdAt: viewedAt, updatedAt: viewedAt)
            context.insert(list)
            context.insert(CustomListItem(listID: list.id, item: item))
            context.insert(PremiereReminder(
                stableID: "movie-550", tmdbID: 550, mediaKind: "movie", title: "Fight Club",
                premiereDate: Date(timeIntervalSince1970: 1_800_000_000), leadDays: 1,
                notificationID: "premiere-movie-550", dateCreated: viewedAt
            ))
            try context.save()
            // Explicitly release both SwiftData handles before the test's
            // deferred cleanup removes the temporary SQLite store.
            legacyContext = nil
            legacyContainer = nil
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: legacyURL.path))

        // Keep the read-only container and every context inside this scope.
        // SwiftData otherwise still holds the SQLite files open when the test's
        // deferred temporary-directory cleanup removes them.
        let backup: WatchlistBackup = try {
            // Reopen using the exact same legacy schema, but disallow all saves.
            let readOnlyConfiguration = ModelConfiguration(
                schema: legacySchema,
                url: legacyURL,
                allowsSave: false,
                cloudKitDatabase: .none
            )
            let readOnlyContainer = try ModelContainer(
                for: legacySchema,
                configurations: [readOnlyConfiguration]
            )
            let readOnlyContext = ModelContext(readOnlyContainer)
            let backup = try WatchlistBackupService.makeBackup(from: readOnlyContext)
            try backup.validate()

            XCTAssertEqual(backup.library.count, 1)
            XCTAssertEqual(backup.library.first?.stableID, "movie-550")
            XCTAssertEqual(backup.library.first?.title, "Fight Club")
            XCTAssertEqual(backup.library.first?.isFavorite, true)
            XCTAssertEqual(backup.library.first?.personalRating, 9)
            XCTAssertEqual(backup.library.first?.personalNotes, "Ska bevaras vid migrering.")
            XCTAssertEqual(backup.episodeProgress.count, 1)
            XCTAssertEqual(backup.episodeProgress.first?.watchedAt, Date(timeIntervalSince1970: 1_700_000_000))
            XCTAssertEqual(backup.episodeHistory.count, 1)
            XCTAssertEqual(backup.movieHistory?.count, 1)
            XCTAssertEqual(backup.importedWorkRatings?.count, 1)
            XCTAssertEqual(backup.customLists.map(\.id), ["legacy-list"])
            XCTAssertEqual(backup.customListItems.count, 1)
            XCTAssertEqual(backup.customListItems.first?.listID, "legacy-list")
            XCTAssertEqual(backup.premiereReminders.count, 1)

            // A write attempt must fail; reopening must still return the original title.
            let protectedEntry = try XCTUnwrap(readOnlyContext.fetch(FetchDescriptor<LibraryEntry>()).first)
            protectedEntry.title = "Must not be saved"
            XCTAssertThrowsError(try readOnlyContext.save())

            let verificationContext = ModelContext(readOnlyContainer)
            let unchangedEntry = try XCTUnwrap(verificationContext.fetch(FetchDescriptor<LibraryEntry>()).first)
            XCTAssertEqual(unchangedEntry.title, "Fight Club")
            XCTAssertTrue(FileManager.default.fileExists(atPath: legacyURL.path))
            return backup
        }()

        // Exercise the production reader as a detached export path as well.
        let detachedBackup = try LegacyWatchlistStoreReader.makeBackup(
            from: legacyURL,
            exportedAt: Date(timeIntervalSince1970: 1_800_000_001)
        )
        XCTAssertEqual(detachedBackup.library.first?.personalNotes, "Ska bevaras vid migrering.")
        XCTAssertEqual(detachedBackup.episodeHistory.count, 1)
        XCTAssertEqual(detachedBackup.customListItems.first?.listID, "legacy-list")
        XCTAssertEqual(detachedBackup.exportedAt, Date(timeIntervalSince1970: 1_800_000_001))

        // The real legacy database must block normal startup before recovery.
        XCTAssertThrowsError(try WatchlistPersistence.makeContainer(applicationSupportDirectory: directory))

        // Simulate an interrupted migration that already created the destination
        // and persisted one valid record, but did not write the completion marker.
        do {
        let interruptedContainer = try WatchlistPersistence.makeMigrationDestinationContainer(
            applicationSupportDirectory: directory,
            sourceSHA256: SHA256.hash(data: try Data(contentsOf: legacyURL)).map { String(format: "%02x", $0) }.joined()
        )
        let interruptedContext = ModelContext(interruptedContainer)
        let partialItem = MediaItem(
            id: 550,
            kind: .movie,
            title: "Fight Club",
            overview: "Legacy record",
            posterPath: "/fight-club.jpg",
            backdropPath: nil,
            releaseDate: "1999-10-15",
            voteAverage: 8.4
        )
        let partialEntry = LibraryEntry(item: partialItem, status: .watched)
        partialEntry.isFavorite = true
        partialEntry.personalRating = 9
        partialEntry.personalNotes = "Ska bevaras vid migrering."
        interruptedContext.insert(partialEntry)

        // Simulate interrupted/corrupted rows with valid identities in every
        // remaining collection. Recovery must repair them from the read-only
        // legacy snapshot instead of silently skipping matching IDs.
        let expectedProgress = try XCTUnwrap(backup.episodeProgress.first)
        let corruptEpisode = TVEpisode(
            id: 999,
            name: "Corrupt episode",
            overview: "Partial write",
            episodeNumber: expectedProgress.episodeNumber,
            seasonNumber: expectedProgress.seasonNumber,
            airDate: nil,
            runtime: nil,
            stillPath: nil,
            voteAverage: 0
        )
        let partialProgress = EpisodeProgress(
            seriesID: expectedProgress.seriesID,
            episode: corruptEpisode,
            isWatched: false
        )
        partialProgress.watchedAt = nil
        partialProgress.dateUpdated = Date(timeIntervalSince1970: 1_600_000_000)
        interruptedContext.insert(partialProgress)

        let expectedEpisodeHistory = try XCTUnwrap(backup.episodeHistory.first)
        interruptedContext.insert(EpisodeWatchEvent(
            id: expectedEpisodeHistory.id,
            seriesID: expectedEpisodeHistory.seriesID,
            episodeID: 999,
            seasonNumber: expectedEpisodeHistory.seasonNumber,
            episodeNumber: expectedEpisodeHistory.episodeNumber,
            episodeTitle: "Corrupt episode history",
            watchedAt: Date(timeIntervalSince1970: 1_600_000_000),
            source: "corrupt"
        ))

        let expectedMovieHistory = try XCTUnwrap(backup.movieHistory?.first)
        interruptedContext.insert(MovieWatchEvent(
            id: expectedMovieHistory.id,
            tmdbID: expectedMovieHistory.tmdbID,
            title: "Corrupt movie history",
            posterPath: nil,
            watchedAt: Date(timeIntervalSince1970: 1_600_000_000),
            source: "corrupt"
        ))

        let expectedRating = try XCTUnwrap(backup.importedWorkRatings?.first)
        interruptedContext.insert(ImportedWorkRating(
            stableID: expectedRating.stableID,
            kind: expectedRating.kind,
            tmdbID: expectedRating.tmdbID,
            seriesID: expectedRating.seriesID,
            seasonNumber: expectedRating.seasonNumber,
            episodeNumber: expectedRating.episodeNumber,
            title: "Corrupt rating",
            score: 1,
            review: "Corrupt",
            isSpoiler: true,
            createdAt: Date(timeIntervalSince1970: 1_600_000_000)
        ))

        let expectedList = try XCTUnwrap(backup.customLists.first)
        interruptedContext.insert(CustomList(
            id: expectedList.id,
            name: "Corrupt list",
            createdAt: Date(timeIntervalSince1970: 1_600_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_600_000_000)
        ))

        let expectedListItem = try XCTUnwrap(backup.customListItems.first)
        let corruptListItemMedia = MediaItem(
            id: expectedListItem.tmdbID,
            kind: MediaKind(rawValue: expectedListItem.mediaKind) ?? .movie,
            title: "Corrupt list item",
            overview: "Partial write",
            posterPath: nil,
            backdropPath: nil,
            releaseDate: nil,
            voteAverage: 0
        )
        interruptedContext.insert(CustomListItem(
            listID: expectedListItem.listID,
            item: corruptListItemMedia
        ))

        let expectedReminder = try XCTUnwrap(backup.premiereReminders.first)
        interruptedContext.insert(PremiereReminder(
            stableID: expectedReminder.stableID,
            tmdbID: expectedReminder.tmdbID,
            mediaKind: expectedReminder.mediaKind,
            title: "Corrupt reminder",
            premiereDate: Date(timeIntervalSince1970: 1_600_000_000),
            leadDays: expectedReminder.leadDays,
            notificationID: expectedReminder.notificationID,
            dateCreated: Date(timeIntervalSince1970: 1_600_000_000)
        ))

        try interruptedContext.save()
        }

        // Exercise the production migration path against the real legacy store.
        // It must complete the partial destination without duplicating its record.
        var migratedContainer: ModelContainer? = try await LegacyWatchlistMigrationService.migrate(
            applicationSupportDirectory: directory
        )
        var destinationContext: ModelContext? = ModelContext(migratedContainer!)

        XCTAssertNoThrow(try WatchlistPersistence.makeContainer(applicationSupportDirectory: directory))

        let restoredLibrary = try destinationContext!.fetch(FetchDescriptor<LibraryEntry>())
        let restoredProgress = try destinationContext!.fetch(FetchDescriptor<EpisodeProgress>())
        let restoredEpisodeHistory = try destinationContext!.fetch(FetchDescriptor<EpisodeWatchEvent>())
        let restoredMovieHistory = try destinationContext!.fetch(FetchDescriptor<MovieWatchEvent>())
        let restoredRatings = try destinationContext!.fetch(FetchDescriptor<ImportedWorkRating>())
        let restoredLists = try destinationContext!.fetch(FetchDescriptor<CustomList>())
        let restoredListItems = try destinationContext!.fetch(FetchDescriptor<CustomListItem>())
        let restoredReminders = try destinationContext!.fetch(FetchDescriptor<PremiereReminder>())

        XCTAssertEqual(restoredLibrary.count, 1)
        XCTAssertEqual(restoredLibrary.first?.personalNotes, "Ska bevaras vid migrering.")
        XCTAssertEqual(restoredLibrary.first?.personalRating, 9)
        XCTAssertEqual(restoredProgress.count, 1)
        XCTAssertEqual(restoredProgress.first?.episodeTitle, "Pilot")
        XCTAssertEqual(restoredProgress.first?.episodeID, 101)
        XCTAssertTrue(restoredProgress.first?.isWatched == true)
        XCTAssertEqual(restoredProgress.first?.watchedAt, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(restoredEpisodeHistory.count, 1)
        XCTAssertEqual(restoredEpisodeHistory.first?.episodeTitle, "Pilot")
        XCTAssertEqual(restoredEpisodeHistory.first?.episodeID, 101)
        XCTAssertEqual(restoredMovieHistory.first?.title, "Fight Club")
        XCTAssertEqual(restoredMovieHistory.first?.posterPath, "/fight-club.jpg")
        XCTAssertEqual(restoredRatings.first?.score, 9.5)
        XCTAssertEqual(restoredRatings.first?.review, "Great")
        XCTAssertEqual(restoredLists.first?.name, "Favoriter")
        XCTAssertEqual(restoredListItems.first?.listID, "legacy-list")
        XCTAssertEqual(restoredListItems.first?.title, "Fight Club")
        XCTAssertEqual(restoredReminders.first?.title, "Fight Club")
        XCTAssertEqual(restoredReminders.first?.premiereDate, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(restoredReminders.first?.notificationID, "premiere-movie-550")

        // Release all handles to the destination before reopening it for retry.
        destinationContext = nil
        migratedContainer = nil

        var retriedContainer: ModelContainer? = try await LegacyWatchlistMigrationService.migrate(
            applicationSupportDirectory: directory
        )
        var retriedContext: ModelContext? = retriedContainer.map(ModelContext.init)
        XCTAssertEqual(try retriedContext!.fetch(FetchDescriptor<LibraryEntry>()).count, 1)
        XCTAssertEqual(try retriedContext!.fetch(FetchDescriptor<EpisodeProgress>()).count, 1)
        XCTAssertEqual(try retriedContext!.fetch(FetchDescriptor<EpisodeWatchEvent>()).count, 1)
        XCTAssertEqual(try retriedContext!.fetch(FetchDescriptor<MovieWatchEvent>()).count, 1)
        XCTAssertEqual(try retriedContext!.fetch(FetchDescriptor<ImportedWorkRating>()).count, 1)
        XCTAssertEqual(try retriedContext!.fetch(FetchDescriptor<CustomList>()).count, 1)
        XCTAssertEqual(try retriedContext!.fetch(FetchDescriptor<CustomListItem>()).count, 1)
        XCTAssertEqual(try retriedContext!.fetch(FetchDescriptor<PremiereReminder>()).count, 1)

        // Release SwiftData/SQLite handles before deferred temporary-store cleanup.
        retriedContext = nil
        retriedContainer = nil

        XCTAssertTrue(FileManager.default.fileExists(atPath: legacyURL.path))
        let finalSourceBackup = try LegacyWatchlistStoreReader.makeBackup(from: legacyURL)
        XCTAssertEqual(finalSourceBackup.library.first?.title, "Fight Club")
        XCTAssertEqual(finalSourceBackup.library.first?.personalNotes, "Ska bevaras vid migrering.")
    }

}
