import XCTest
import SwiftData
@testable import WATCHLIST

@MainActor
final class WatchlistSchemaMigrationTests: XCTestCase {
    private func makeStoreURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WatchlistSchemaTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("V1.store")
    }

    private func seedV1Store(at storeURL: URL) throws {
        let v1Schema = Schema(versionedSchema: WatchlistSchemaV1.self)
        let v1Configuration = ModelConfiguration(
            "WatchlistV1Fixture",
            schema: v1Schema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let v1Container = try ModelContainer(for: v1Schema, configurations: [v1Configuration])
        let v1Context = ModelContext(v1Container)

        let item = MediaItem(
            id: 501,
            kind: .movie,
            title: "Migration fixture",
            overview: "Must survive V1 to V2",
            releaseDate: "2025-01-02"
        )
        let entry = LibraryEntry(item: item, status: .watched)
        entry.personalNotes = "Preserve this note"
        entry.personalRating = 9
        v1Context.insert(entry)

        let list = CustomList(
            id: "fixture-list",
            name: "Fixture list",
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
        )
        v1Context.insert(list)
        v1Context.insert(CustomListItem(listID: list.id, item: item))

        let episode = TVEpisode(
            id: 50101,
            name: "Pilot",
            overview: "Fixture episode",
            episodeNumber: 1,
            seasonNumber: 1,
            airDate: "2025-01-03",
            runtime: 45,
            stillPath: nil,
            voteAverage: 8
        )
        let progress = EpisodeProgress(seriesID: 501, episode: episode, isWatched: true)
        progress.watchedAt = Date(timeIntervalSince1970: 1_700_000_200)
        v1Context.insert(progress)
        v1Context.insert(EpisodeWatchEvent(
            seriesID: 501,
            episode: episode,
            watchedAt: Date(timeIntervalSince1970: 1_700_000_300),
            source: "fixture"
        ))
        v1Context.insert(MovieWatchEvent(
            tmdbID: 501,
            title: item.title,
            posterPath: nil,
            watchedAt: Date(timeIntervalSince1970: 1_700_000_400),
            source: "fixture"
        ))
        v1Context.insert(ImportedWorkRating(
            stableID: "episode-501-s1-e1",
            kind: "episode",
            tmdbID: 50101,
            seriesID: 501,
            seasonNumber: 1,
            episodeNumber: 1,
            title: "Pilot",
            score: 9,
            review: "Fixture review",
            isSpoiler: false,
            createdAt: Date(timeIntervalSince1970: 1_700_000_500)
        ))
        v1Context.insert(PremiereReminder(
            stableID: item.stableID,
            tmdbID: item.id,
            mediaKind: item.kind.rawValue,
            title: item.title,
            premiereDate: Date(timeIntervalSince1970: 1_800_000_000),
            leadDays: 7,
            notificationID: "premiere-\(item.stableID)",
            dateCreated: Date(timeIntervalSince1970: 1_700_000_600)
        ))
        try v1Context.save()
    }

    private func makeV2Container(at storeURL: URL) throws -> ModelContainer {
        let schema = Schema(versionedSchema: WatchlistSchemaV2.self)
        let configuration = ModelConfiguration(
            "WatchlistV2Fixture",
            schema: schema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        return try ModelContainer(
            for: schema,
            migrationPlan: WatchlistSchemaMigrationPlan.self,
            configurations: [configuration]
        )
    }

    private func migrateAndWriteReceipt(at storeURL: URL) throws -> UUID {
        let container = try makeV2Container(at: storeURL)
        let context = ModelContext(container)

        let migratedEntries = try context.fetch(FetchDescriptor<LibraryEntry>())
        XCTAssertEqual(migratedEntries.count, 1)
        XCTAssertEqual(migratedEntries.first?.stableID, "movie-501")
        XCTAssertEqual(migratedEntries.first?.title, "Migration fixture")
        XCTAssertEqual(migratedEntries.first?.personalNotes, "Preserve this note")
        XCTAssertEqual(migratedEntries.first?.personalRating, 9)
        XCTAssertEqual(migratedEntries.first?.status, .watched)
        XCTAssertEqual(try context.fetch(FetchDescriptor<CustomList>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<CustomListItem>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<EpisodeProgress>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<EpisodeWatchEvent>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<MovieWatchEvent>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<ImportedWorkRating>()).count, 1)

        let reminders = try context.fetch(FetchDescriptor<PremiereReminder>())
        XCTAssertEqual(reminders.count, 1)
        XCTAssertEqual(reminders.first?.notificationID, "premiere-movie-501")

        let identity = UUID()
        context.insert(WatchlistInstallationReceipt(
            storeIdentity: identity,
            schemaMajorVersion: 2,
            migrationSourceFingerprint: "fixture-source-fingerprint"
        ))
        try context.save()

        // Ordinary library writes must not invalidate or replace the store receipt.
        let entry = try XCTUnwrap(context.fetch(FetchDescriptor<LibraryEntry>()).first)
        entry.personalNotes = "Updated after migration"
        try context.save()
        return identity
    }

    private func readReceipt(from storeURL: URL) throws -> WatchlistInstallationReceipt? {
        let container = try makeV2Container(at: storeURL)
        let context = ModelContext(container)
        return try context.fetch(FetchDescriptor<WatchlistInstallationReceipt>()).first
    }

    func testExistingUnversionedPrivateStoreCanOpenWithV2MigrationPlan() throws {
        let storeURL = try makeStoreURL()
        defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }

        // This matches the nine-model explicit private-store schema used by the
        // current production app before VersionedSchema is introduced.
        let legacySchema = Schema([
            LibraryEntry.self,
            EpisodeProgress.self,
            CachedNextEpisode.self,
            EpisodeWatchEvent.self,
            MovieWatchEvent.self,
            ImportedWorkRating.self,
            PremiereReminder.self,
            CustomList.self,
            CustomListItem.self
        ])
        let legacyConfiguration = ModelConfiguration(
            "ExistingUnversionedPrivateStore",
            schema: legacySchema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        do {
            let legacyContainer = try ModelContainer(
                for: legacySchema,
                configurations: [legacyConfiguration]
            )
            let context = ModelContext(legacyContainer)
            context.insert(LibraryEntry(item: MediaItem(
                id: 777,
                kind: .movie,
                title: "Existing private store",
                overview: "Must remain readable",
                releaseDate: "2024-07-01"
            ), status: .watched))
            try context.save()
        }

        let versionedSchema = Schema(versionedSchema: WatchlistSchemaV2.self)
        let versionedConfiguration = ModelConfiguration(
            "ExistingUnversionedPrivateStore",
            schema: versionedSchema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(
            for: versionedSchema,
            migrationPlan: WatchlistSchemaMigrationPlan.self,
            configurations: [versionedConfiguration]
        )
        let context = ModelContext(container)
        let entries = try context.fetch(FetchDescriptor<LibraryEntry>())
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.stableID, "movie-777")
        XCTAssertEqual(entries.first?.title, "Existing private store")
    }

    func testV1StoreMigratesToV2AndReceiptPersistsAcrossContainers() throws {
        let storeURL = try makeStoreURL()
        defer { try? FileManager.default.removeItem(at: storeURL.deletingLastPathComponent()) }

        try seedV1Store(at: storeURL)
        let identity = try migrateAndWriteReceipt(at: storeURL)

        let receipt = try readReceipt(from: storeURL)
        XCTAssertEqual(receipt?.storeIdentity, identity)
        XCTAssertEqual(receipt?.schemaMajorVersion, 2)
        XCTAssertEqual(receipt?.migrationSourceFingerprint, "fixture-source-fingerprint")

        let container = try makeV2Container(at: storeURL)
        let context = ModelContext(container)
        let entry = try XCTUnwrap(context.fetch(FetchDescriptor<LibraryEntry>()).first)
        XCTAssertEqual(entry.personalNotes, "Updated after migration")
    }
    func testExistingPrivateStoreWithoutReceiptIsUpgradedWithoutLosingRecords() throws {
        let support = FileManager.default.temporaryDirectory
            .appendingPathComponent("WatchlistExistingStore-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: support) }

        let directory = support.appendingPathComponent(
            WatchlistPersistence.storeDirectoryName,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let storeURL = directory.appendingPathComponent(WatchlistPersistence.storeFileName)

        let legacySchema = Schema([
            LibraryEntry.self,
            EpisodeProgress.self,
            CachedNextEpisode.self,
            EpisodeWatchEvent.self,
            MovieWatchEvent.self,
            ImportedWorkRating.self,
            PremiereReminder.self,
            CustomList.self,
            CustomListItem.self
        ])
        let configuration = ModelConfiguration(
            "ExistingPrivateStoreWithoutReceipt",
            schema: legacySchema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let original = try ModelContainer(for: legacySchema, configurations: [configuration])
        let originalContext = ModelContext(original)
        originalContext.insert(LibraryEntry(item: MediaItem(
            id: 880,
            kind: .movie,
            title: "Existing Watchlist record",
            overview: "Must survive receipt upgrade",
            releaseDate: "2025-03-04"
        ), status: .watched))
        let episode = TVEpisode(
            id: 88001,
            name: "Cached episode",
            overview: "Cache record",
            episodeNumber: 1,
            seasonNumber: 1,
            airDate: "2025-03-05",
            runtime: 42,
            stillPath: nil,
            voteAverage: 8
        )
        originalContext.insert(CachedNextEpisode(seriesID: 880, episode: episode))
        try originalContext.save()

        let upgraded = try WatchlistPersistence.makeContainer(
            applicationSupportDirectory: support
        )
        let context = ModelContext(upgraded)
        let entries = try context.fetch(FetchDescriptor<LibraryEntry>())
        let cachedEpisodes = try context.fetch(FetchDescriptor<CachedNextEpisode>())
        let receipts = try context.fetch(FetchDescriptor<WatchlistInstallationReceipt>())

        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.stableID, "movie-880")
        XCTAssertEqual(entries.first?.title, "Existing Watchlist record")
        XCTAssertEqual(cachedEpisodes.count, 1)
        XCTAssertEqual(cachedEpisodes.first?.episodeID, 88001)
        XCTAssertEqual(receipts.count, 1)
        XCTAssertEqual(receipts.first?.key, "watchlist-private-store")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: support.appendingPathComponent(WatchlistPersistence.installationMarkerFileName).path
        ))
    }

    func testPreviouslyVerifiedLegacyMarkerUpgradesWithoutReplacingPrivateStore() throws {
        let support = FileManager.default.temporaryDirectory
            .appendingPathComponent("WatchlistLegacyMarker-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: support) }
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)

        let legacyURL = WatchlistPersistence.legacyStoreURL(applicationSupportDirectory: support)
        let legacySchema = Schema([
            LibraryEntry.self,
            EpisodeProgress.self,
            EpisodeWatchEvent.self,
            MovieWatchEvent.self,
            ImportedWorkRating.self,
            PremiereReminder.self,
            CustomList.self,
            CustomListItem.self
        ])
        let legacyConfiguration = ModelConfiguration(
            schema: legacySchema,
            url: legacyURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let legacyContainer = try ModelContainer(for: legacySchema, configurations: [legacyConfiguration])
        let legacyContext = ModelContext(legacyContainer)
        legacyContext.insert(LibraryEntry(item: MediaItem(
            id: 881,
            kind: .movie,
            title: "Verified legacy record",
            overview: "Source remains untouched",
            releaseDate: "2025-03-06"
        ), status: .watched))
        try legacyContext.save()

        let privateDirectory = support.appendingPathComponent(
            WatchlistPersistence.storeDirectoryName,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: privateDirectory, withIntermediateDirectories: true)
        let privateURL = WatchlistPersistence.storeURL(applicationSupportDirectory: support)
        let privateSchema = Schema([
            LibraryEntry.self,
            EpisodeProgress.self,
            CachedNextEpisode.self,
            EpisodeWatchEvent.self,
            MovieWatchEvent.self,
            ImportedWorkRating.self,
            PremiereReminder.self,
            CustomList.self,
            CustomListItem.self
        ])
        let privateConfiguration = ModelConfiguration(
            schema: privateSchema,
            url: privateURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let privateContainer = try ModelContainer(for: privateSchema, configurations: [privateConfiguration])
        let privateContext = ModelContext(privateContainer)
        privateContext.insert(LibraryEntry(item: MediaItem(
            id: 881,
            kind: .movie,
            title: "Verified legacy record",
            overview: "Source remains untouched",
            releaseDate: "2025-03-06"
        ), status: .watched))
        try privateContext.save()

        try Data("Watchlist legacy migration verified".utf8).write(
            to: support.appendingPathComponent(WatchlistPersistence.migrationMarkerFileName),
            options: .atomic
        )

        let upgraded = try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)
        let context = ModelContext(upgraded)
        let entries = try context.fetch(FetchDescriptor<LibraryEntry>())
        let receipts = try context.fetch(FetchDescriptor<WatchlistInstallationReceipt>())
        let marker = try String(
            contentsOf: support.appendingPathComponent(WatchlistPersistence.migrationMarkerFileName),
            encoding: .utf8
        )

        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.title, "Verified legacy record")
        XCTAssertEqual(receipts.count, 1)
        XCTAssertNotEqual(marker, "Watchlist legacy migration verified")
        XCTAssertTrue(marker.contains("sourceSHA256"))
    }

}
