import XCTest
import SwiftData
@testable import WATCHLIST

@MainActor
final class LegacyWatchlistMigrationTests: XCTestCase {
    private func makeSupportDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WatchlistMigrationTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func schema() -> Schema {
        Schema([
            LibraryEntry.self,
            EpisodeProgress.self,
            EpisodeWatchEvent.self,
            MovieWatchEvent.self,
            ImportedWorkRating.self,
            PremiereReminder.self,
            CustomList.self,
            CustomListItem.self
        ])
    }

    private func mediaItem(id: Int, title: String) -> MediaItem {
        MediaItem(
            id: id,
            kind: .movie,
            title: title,
            overview: "Legacy overview",
            posterPath: "/legacy-poster.jpg",
            backdropPath: "/legacy-backdrop.jpg",
            releaseDate: "2020-01-02",
            voteAverage: 7.8
        )
    }

    private func createLegacyStore(in supportDirectory: URL, title: String = "Original library title") throws {
        let legacyURL = WatchlistPersistence.legacyStoreURL(
            applicationSupportDirectory: supportDirectory
        )
        let legacySchema = schema()
        let configuration = ModelConfiguration(
            schema: legacySchema,
            url: legacyURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: legacySchema, configurations: [configuration])
        let context = ModelContext(container)
        let item = mediaItem(id: 42, title: title)
        let entry = LibraryEntry(item: item)
        entry.personalNotes = "Keep this note"
        entry.isFavorite = true
        entry.personalRating = 9
        context.insert(entry)

        let list = CustomList(
            id: "legacy-favorites",
            name: "Legacy favorites",
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
        )
        context.insert(list)
        let membership = CustomListItem(listID: list.id, item: item)
        membership.dateAdded = Date(timeIntervalSince1970: 1_700_000_200)
        context.insert(membership)

        let episode = TVEpisode(
            id: 42001,
            name: "Pilot",
            overview: "First episode",
            episodeNumber: 1,
            seasonNumber: 1,
            airDate: "2020-01-02",
            runtime: 45,
            stillPath: "/pilot.jpg",
            voteAverage: 8.4
        )
        let progress = EpisodeProgress(seriesID: 42, episode: episode, isWatched: true)
        progress.watchedAt = Date(timeIntervalSince1970: 1_700_000_300)
        progress.dateUpdated = Date(timeIntervalSince1970: 1_700_000_400)
        context.insert(progress)
        context.insert(EpisodeWatchEvent(
            seriesID: 42,
            episode: episode,
            watchedAt: Date(timeIntervalSince1970: 1_700_000_500),
            source: "legacy-test"
        ))
        context.insert(MovieWatchEvent(
            tmdbID: 42,
            title: title,
            posterPath: "/legacy-poster.jpg",
            watchedAt: Date(timeIntervalSince1970: 1_700_000_600),
            source: "legacy-test"
        ))
        context.insert(ImportedWorkRating(
            stableID: "episode-42-s1-e1",
            kind: "episode",
            tmdbID: 42,
            seriesID: 42,
            seasonNumber: 1,
            episodeNumber: 1,
            title: "Pilot",
            score: 9.5,
            review: "Excellent pilot",
            isSpoiler: true,
            createdAt: Date(timeIntervalSince1970: 1_700_000_700)
        ))
        context.insert(PremiereReminder(
            stableID: item.stableID,
            tmdbID: item.id,
            mediaKind: item.kind.rawValue,
            title: item.title,
            premiereDate: Date(timeIntervalSince1970: 1_800_000_000),
            leadDays: 7,
            notificationID: "premiere-\(item.stableID)",
            dateCreated: Date(timeIntervalSince1970: 1_700_000_800)
        ))
        try context.save()
    }

    private func createIncompleteDestination(in supportDirectory: URL) throws {
        let legacyURL = WatchlistPersistence.legacyStoreURL(applicationSupportDirectory: supportDirectory)
        let fingerprint = try WatchlistPersistence.sha256(ofStoreAt: legacyURL)
        try WatchlistPersistence.prepareMigrationAttempt(
            applicationSupportDirectory: supportDirectory,
            sourceSHA256: fingerprint
        )
        let container = try WatchlistPersistence.makeMigrationDestinationContainer(
            applicationSupportDirectory: supportDirectory,
            sourceSHA256: fingerprint
        )
        let context = ModelContext(container)
        context.insert(LibraryEntry(item: mediaItem(id: 42, title: "Incomplete stale destination")))
        try context.save()
    }

    private func updateLegacyStoreTitle(in supportDirectory: URL, title: String) throws {
        let legacyURL = WatchlistPersistence.legacyStoreURL(
            applicationSupportDirectory: supportDirectory
        )
        let configuration = ModelConfiguration(
            schema: schema(),
            url: legacyURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema(), configurations: [configuration])
        let context = ModelContext(container)
        let entry = try XCTUnwrap(context.fetch(FetchDescriptor<LibraryEntry>()).first)
        entry.title = title
        try context.save()
    }

    func testOnlyLegacyStoreErrorRequiresMigrationRecoveryActions() throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }
        let legacyURL = WatchlistPersistence.legacyStoreURL(applicationSupportDirectory: support)
        let privateURL = WatchlistPersistence.storeURL(applicationSupportDirectory: support)

        XCTAssertTrue(WatchlistPersistence.requiresLegacyMigration(
            for: WatchlistPersistence.PersistenceStartupError.legacyStoreRequiresMigration(legacyURL)
        ))
        XCTAssertFalse(WatchlistPersistence.requiresLegacyMigration(
            for: WatchlistPersistence.PersistenceStartupError.migrationManifestInvalid(legacyURL)
        ))
        XCTAssertFalse(WatchlistPersistence.requiresLegacyMigration(
            for: WatchlistPersistence.PersistenceStartupError.installationEvidenceMissing(privateURL)
        ))
        XCTAssertFalse(WatchlistPersistence.requiresLegacyMigration(
            for: WatchlistPersistence.PersistenceStartupError.installationEvidenceInvalid(privateURL)
        ))
        XCTAssertFalse(WatchlistPersistence.requiresLegacyMigration(
            for: WatchlistPersistence.PersistenceStartupError.databaseMissing(privateURL)
        ))
        XCTAssertFalse(WatchlistPersistence.requiresLegacyMigration(
            for: WatchlistPersistence.PersistenceStartupError.existingDestinationRequiresRecovery(privateURL)
        ))
        XCTAssertFalse(WatchlistPersistence.requiresLegacyMigration(
            for: NSError(domain: "WatchlistTest", code: 1)
        ))
    }

    func testStartupBlocksInsteadOfOpeningAnEmptyPrivateStoreWhenLegacyStoreExists() throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }
        try createLegacyStore(in: support)

        XCTAssertThrowsError(try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)) { error in
            XCTAssertTrue(error is WatchlistPersistence.PersistenceStartupError)
        }
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: WatchlistPersistence.storeURL(applicationSupportDirectory: support).path
            )
        )
    }

    func testMigrationCopiesLibraryAndPreservesOriginalLegacyDatabaseBytes() async throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }
        try createLegacyStore(in: support)
        let legacyURL = WatchlistPersistence.legacyStoreURL(applicationSupportDirectory: support)
        // Opening the legacy SwiftData store read-only may perform SQLite housekeeping
        // before the migration snapshot. Establish the baseline after that read-only
        // access, then verify the migration itself leaves the source unchanged.
        _ = try LegacyWatchlistStoreReader.makeBackup(from: legacyURL)
        let actorSnapshot = try await LegacyWatchlistStoreReader.makeBackupOffMainActor(from: legacyURL)
        XCTAssertEqual(actorSnapshot.library.map(\.stableID), ["movie-42"])
        XCTAssertEqual(actorSnapshot.episodeProgress.count, 1)
        let originalFingerprint = try WatchlistPersistence.sha256(ofStoreAt: legacyURL)

        let migratedContainer = try await LegacyWatchlistMigrationService.migrate(
            applicationSupportDirectory: support
        )
        let context = ModelContext(migratedContainer)
        let entries = try context.fetch(FetchDescriptor<LibraryEntry>())
        let migrated = try XCTUnwrap(entries.first)

        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(migrated.stableID, "movie-42")
        XCTAssertEqual(migrated.title, "Original library title")
        XCTAssertEqual(migrated.personalNotes, "Keep this note")
        XCTAssertTrue(migrated.isFavorite)
        XCTAssertEqual(migrated.personalRating, 9)
        XCTAssertEqual(try context.fetch(FetchDescriptor<EpisodeProgress>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<EpisodeWatchEvent>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<MovieWatchEvent>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<ImportedWorkRating>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<CustomList>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<CustomListItem>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<PremiereReminder>()).count, 1)
        XCTAssertEqual(
            try context.fetch(FetchDescriptor<ImportedWorkRating>()).first?.review,
            "Excellent pilot"
        )
        XCTAssertEqual(
            try context.fetch(FetchDescriptor<CustomListItem>()).first?.dateAdded,
            Date(timeIntervalSince1970: 1_700_000_200)
        )
        XCTAssertEqual(try WatchlistPersistence.sha256(ofStoreAt: legacyURL), originalFingerprint)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: support.appendingPathComponent(WatchlistPersistence.migrationMarkerFileName).path
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: support.appendingPathComponent(WatchlistPersistence.migrationAttemptMarkerFileName).path
            )
        )
        XCTAssertEqual(
            WatchlistPersistence.storeURL(applicationSupportDirectory: support).lastPathComponent,
            "Watchlist.store"
        )
        XCTAssertNoThrow(try WatchlistPersistence.makeContainer(applicationSupportDirectory: support))
    }

    func testInterruptedCompletionCanResumeMigrationWhenFinalMarkerWasNotWritten() async throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }
        try createLegacyStore(in: support)

        _ = try await LegacyWatchlistMigrationService.migrate(applicationSupportDirectory: support)

        // Simulate termination after installation evidence was written but before
        // the final migration-complete marker was committed.
        let migrationMarker = support.appendingPathComponent(WatchlistPersistence.migrationMarkerFileName)
        try FileManager.default.removeItem(at: migrationMarker)
        let legacyURL = WatchlistPersistence.legacyStoreURL(applicationSupportDirectory: support)
        let fingerprint = try WatchlistPersistence.sha256(ofStoreAt: legacyURL)
        // Recreate the durable in-progress record that would still exist if the
        // process stopped before markMigrationComplete removed it.
        let attemptMarker = support.appendingPathComponent(WatchlistPersistence.migrationAttemptMarkerFileName)
        let attempt = [
            "manifestVersion": 1,
            "sourceFileName": legacyURL.lastPathComponent,
            "sourceSHA256": fingerprint,
            "startedAt": "2026-12-30T00:00:00Z"
        ] as [String : Any]
        let attemptData = try JSONSerialization.data(withJSONObject: attempt, options: [.prettyPrinted, .sortedKeys])
        try attemptData.write(to: attemptMarker, options: .atomic)

        XCTAssertThrowsError(try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)) { error in
            guard case WatchlistPersistence.PersistenceStartupError.legacyStoreRequiresMigration = error else {
                return XCTFail("Expected migration recovery after an interrupted completion, received \(error)")
            }
            XCTAssertTrue(WatchlistPersistence.requiresLegacyMigration(for: error))
        }

        let resumed = try await LegacyWatchlistMigrationService.migrate(applicationSupportDirectory: support)
        let context = ModelContext(resumed)
        let entries = try context.fetch(FetchDescriptor<LibraryEntry>())
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.title, "Original library title")
        XCTAssertNoThrow(try WatchlistPersistence.makeContainer(applicationSupportDirectory: support))
    }

    func testRetryRebuildsAnIncompleteDestinationFromTheUntouchedLegacySource() async throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }
        try createLegacyStore(in: support)
        // Stabilize SQLite sidecar state before recording the attempt fingerprint.
        // The read-only snapshot may checkpoint WAL metadata; this test targets
        // recovery from an incomplete destination, not source mutation detection.
        let legacyURL = WatchlistPersistence.legacyStoreURL(applicationSupportDirectory: support)
        _ = try LegacyWatchlistStoreReader.makeBackup(from: legacyURL)
        try createIncompleteDestination(in: support)
        let unrelatedFile = support
            .appendingPathComponent(WatchlistPersistence.storeDirectoryName, isDirectory: true)
            .appendingPathComponent("recovery-notes.txt")
        try Data("Preserve this file".utf8).write(to: unrelatedFile)

        let migratedContainer = try await LegacyWatchlistMigrationService.migrate(
            applicationSupportDirectory: support
        )
        let context = ModelContext(migratedContainer)
        let entries = try context.fetch(FetchDescriptor<LibraryEntry>())

        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.title, "Original library title")
        XCTAssertEqual(entries.first?.personalNotes, "Keep this note")
        XCTAssertEqual(try String(contentsOf: unrelatedFile, encoding: .utf8), "Preserve this file")
    }

    func testStartupRejectsACompletionManifestWhenLegacySourceChanges() async throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }
        try createLegacyStore(in: support)

        // Stabilize SQLite sidecar state before the migration test. Opening a
        // SwiftData store read-only can perform housekeeping; this test targets
        // startup validation of a completed manifest, not snapshot creation.
        let legacyURL = WatchlistPersistence.legacyStoreURL(applicationSupportDirectory: support)
        _ = try LegacyWatchlistStoreReader.makeBackup(from: legacyURL)

        _ = try await LegacyWatchlistMigrationService.migrate(applicationSupportDirectory: support)
        try updateLegacyStoreTitle(in: support, title: "Changed after migration")

        XCTAssertThrowsError(try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)) { error in
            XCTAssertTrue(error is WatchlistPersistence.PersistenceStartupError)
            XCTAssertTrue(error.localizedDescription.contains("does not match"))
        }
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: WatchlistPersistence.storeURL(applicationSupportDirectory: support).path
            )
        )
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: WatchlistPersistence.legacyStoreURL(applicationSupportDirectory: support).path
            )
        )

        // The private destination may contain newer user edits. Without an explicit
        // in-progress marker from the migration attempt, automatic recovery must refuse
        // to erase or replace it, even when the legacy source has changed.
        do {
            _ = try await LegacyWatchlistMigrationService.migrate(applicationSupportDirectory: support)
            XCTFail("Migration must not overwrite an existing private destination.")
        } catch {
            guard case WatchlistPersistence.PersistenceStartupError.migrationManifestInvalid = error else {
                return XCTFail("Expected migrationManifestInvalid after the legacy source changed, received \(error)")
            }
        }
        let privateURL = WatchlistPersistence.storeURL(applicationSupportDirectory: support)
        let privateSchema = Schema(versionedSchema: WatchlistSchemaV2.self)
        let privateConfiguration = ModelConfiguration(
            schema: privateSchema,
            url: privateURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let preservedContainer = try ModelContainer(
            for: privateSchema,
            migrationPlan: WatchlistSchemaMigrationPlan.self,
            configurations: [privateConfiguration]
        )
        let preservedContext = ModelContext(preservedContainer)
        let preservedEntries = try preservedContext.fetch(FetchDescriptor<LibraryEntry>())
        XCTAssertEqual(preservedEntries.first?.title, "Original library title")
    }

    func testRetryRejectsStaleAttemptMarkerWhenLegacySourceChanges() async throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }
        try createLegacyStore(in: support)
        try createIncompleteDestination(in: support)
        try updateLegacyStoreTitle(in: support, title: "Changed after interrupted migration")

        do {
            _ = try await LegacyWatchlistMigrationService.migrate(applicationSupportDirectory: support)
            XCTFail("A stale migration-attempt marker must not authorize rebuilding from a changed source.")
        } catch {
            guard case WatchlistPersistence.PersistenceStartupError.existingDestinationRequiresRecovery = error else {
                return XCTFail("Expected existingDestinationRequiresRecovery, received \(error)")
            }
        }

        let privateURL = WatchlistPersistence.storeURL(applicationSupportDirectory: support)
        let configuration = ModelConfiguration(
            schema: Schema(versionedSchema: WatchlistSchemaV2.self),
            url: privateURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let preservedContainer = try ModelContainer(
            for: Schema(versionedSchema: WatchlistSchemaV2.self),
            migrationPlan: WatchlistSchemaMigrationPlan.self,
            configurations: [configuration]
        )
        let context = ModelContext(preservedContainer)
        let entries = try context.fetch(FetchDescriptor<LibraryEntry>())
        XCTAssertEqual(entries.first?.title, "Incomplete stale destination")
    }

    func testStartupDoesNotTreatLegacyWALOnlyAsFreshInstall() throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }

        let legacyURL = WatchlistPersistence.legacyStoreURL(applicationSupportDirectory: support)
        let walURL = URL(fileURLWithPath: legacyURL.path + "-wal")
        let walContents = Data("legacy-uncheckpointed-user-data".utf8)
        try walContents.write(to: walURL)

        XCTAssertThrowsError(try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)) { error in
            guard case WatchlistPersistence.PersistenceStartupError.legacyStoreRequiresMigration = error else {
                return XCTFail("Expected legacyStoreRequiresMigration, received \(error)")
            }
        }
        XCTAssertEqual(try Data(contentsOf: walURL), walContents)
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: WatchlistPersistence.storeURL(applicationSupportDirectory: support).path
            )
        )
    }

    func testMigrationRefusesToDeleteOrphanedPrivateStoreSidecars() async throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }
        try createLegacyStore(in: support)

        let privateURL = WatchlistPersistence.storeURL(applicationSupportDirectory: support)
        let directory = privateURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let walURL = URL(fileURLWithPath: privateURL.path + "-wal")
        let walContents = Data("newer-uncheckpointed-user-data".utf8)
        try walContents.write(to: walURL)

        // Stabilize the legacy store before asserting the destination-sidecar guard.
        // Opening a SwiftData store read-only can perform SQLite housekeeping; that
        // source-side behavior must not mask the private destination safety check.
        let legacyURL = WatchlistPersistence.legacyStoreURL(applicationSupportDirectory: support)
        _ = try LegacyWatchlistStoreReader.makeBackup(from: legacyURL)

        do {
            _ = try await LegacyWatchlistMigrationService.migrate(applicationSupportDirectory: support)
            XCTFail("Migration must not delete an orphaned private WAL file.")
        } catch {
            guard case WatchlistPersistence.PersistenceStartupError.existingDestinationRequiresRecovery = error else {
                return XCTFail("Expected existingDestinationRequiresRecovery, received \(error)")
            }
        }

        XCTAssertEqual(try Data(contentsOf: walURL), walContents)
    }

    func testFreshInstallWritesMatchingInstallationMarkerAndSwiftDataReceipt() throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }

        let container = try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)
        let markerURL = support.appendingPathComponent(WatchlistPersistence.installationMarkerFileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: markerURL.path))

        let data = try Data(contentsOf: markerURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest = try decoder.decode(InstallationMarkerFixture.self, from: data)
        let context = ModelContext(container)
        let receipts = try context.fetch(FetchDescriptor<WatchlistInstallationReceipt>())
        XCTAssertEqual(receipts.count, 1)
        XCTAssertEqual(receipts.first?.storeIdentity, manifest.storeIdentity)
        XCTAssertEqual(receipts.first?.schemaMajorVersion, 2)
    }

    func testStartupBlocksWhenInstallationMarkerExistsButPrivateDatabaseIsMissing() throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }

        _ = try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)
        let storeURL = WatchlistPersistence.storeURL(applicationSupportDirectory: support)
        let markerURL = support.appendingPathComponent(WatchlistPersistence.installationMarkerFileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: markerURL.path))

        for suffix in ["", "-wal", "-shm", "-journal"] {
            let fileURL = URL(fileURLWithPath: storeURL.path + suffix)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
        }

        XCTAssertThrowsError(try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)) { error in
            guard case WatchlistPersistence.PersistenceStartupError.databaseMissing = error else {
                return XCTFail("Expected databaseMissing, received \(error)")
            }
        }
    }

    private struct InstallationMarkerFixture: Decodable {
        let storeIdentity: UUID
        let schemaMajorVersion: Int
    }

    func testFreshInstallCreatesOnlyThePrivateWatchlistStore() throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }

        _ = try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)

        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: WatchlistPersistence.storeURL(applicationSupportDirectory: support).path
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: WatchlistPersistence.legacyStoreURL(applicationSupportDirectory: support).path
            )
        )
    }

    func testStartupReconstructsMissingInstallationMarkerFromVerifiedReceipt() throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }

        let initialContainer = try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)
        let initialContext = ModelContext(initialContainer)
        let initialReceipts = try initialContext.fetch(FetchDescriptor<WatchlistInstallationReceipt>())
        let identity = try XCTUnwrap(initialReceipts.first?.storeIdentity)
        XCTAssertEqual(initialReceipts.count, 1)

        let markerURL = support.appendingPathComponent(WatchlistPersistence.installationMarkerFileName)
        try FileManager.default.removeItem(at: markerURL)

        // Simulates termination after the in-store receipt was committed but before
        // the independent installation marker could be written.
        let recoveredContainer = try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)
        let recoveredContext = ModelContext(recoveredContainer)
        let recoveredReceipts = try recoveredContext.fetch(FetchDescriptor<WatchlistInstallationReceipt>())
        XCTAssertEqual(recoveredReceipts.count, 1)
        XCTAssertEqual(recoveredReceipts.first?.storeIdentity, identity)
        XCTAssertTrue(FileManager.default.fileExists(atPath: markerURL.path))

        let data = try Data(contentsOf: markerURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest = try decoder.decode(InstallationMarkerFixture.self, from: data)
        XCTAssertEqual(manifest.storeIdentity, identity)
        XCTAssertEqual(manifest.schemaMajorVersion, 2)
    }


    func testStartupRejectsInstallationMarkerWhenPrivateStoreReceiptIsMissing() throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }

        let container = try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)
        let context = ModelContext(container)
        let receipts = try context.fetch(FetchDescriptor<WatchlistInstallationReceipt>())
        XCTAssertEqual(receipts.count, 1)
        for receipt in receipts {
            context.delete(receipt)
        }
        try context.save()

        let markerURL = support.appendingPathComponent(WatchlistPersistence.installationMarkerFileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: markerURL.path))

        XCTAssertThrowsError(try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)) { error in
            guard case WatchlistPersistence.PersistenceStartupError.installationEvidenceInvalid = error else {
                return XCTFail("Expected installationEvidenceInvalid, received \\(error)")
            }
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: markerURL.path))
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: WatchlistPersistence.storeURL(applicationSupportDirectory: support).path
            )
        )
    }

    func testMigrationCompletionRejectsReceiptWithUnexpectedKeyBeforeWritingMarkers() throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }

        let container = try WatchlistPersistence.makeContainer(applicationSupportDirectory: support)
        let context = ModelContext(container)
        let receipts = try context.fetch(FetchDescriptor<WatchlistInstallationReceipt>())
        let receipt = try XCTUnwrap(receipts.first)
        receipt.key = "unexpected-store-key"
        try context.save()

        let installationMarker = support.appendingPathComponent(WatchlistPersistence.installationMarkerFileName)
        try FileManager.default.removeItem(at: installationMarker)

        XCTAssertThrowsError(
            try WatchlistPersistence.markMigrationComplete(
                applicationSupportDirectory: support,
                sourceSHA256: String(repeating: "a", count: 64)
            )
        ) { error in
            guard case WatchlistPersistence.PersistenceStartupError.installationEvidenceInvalid = error else {
                return XCTFail("Expected installationEvidenceInvalid, received \(error)")
            }
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: installationMarker.path))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: support.appendingPathComponent(WatchlistPersistence.migrationMarkerFileName).path
            )
        )
    }


    func testCompletedMigrationCanBeReopenedRepeatedlyWithoutDuplicatingRecords() async throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }
        try createLegacyStore(in: support)

        let legacyURL = WatchlistPersistence.legacyStoreURL(applicationSupportDirectory: support)
        _ = try LegacyWatchlistStoreReader.makeBackup(from: legacyURL)

        let firstContainer = try await LegacyWatchlistMigrationService.migrate(
            applicationSupportDirectory: support
        )
        let firstContext = ModelContext(firstContainer)
        let firstLibraryCount = try firstContext.fetch(FetchDescriptor<LibraryEntry>()).count
        let firstEpisodeHistoryCount = try firstContext.fetch(FetchDescriptor<EpisodeWatchEvent>()).count
        let firstMovieHistoryCount = try firstContext.fetch(FetchDescriptor<MovieWatchEvent>()).count
        let sourceFingerprint = try WatchlistPersistence.sha256(ofStoreAt: legacyURL)

        let secondContainer = try await LegacyWatchlistMigrationService.migrate(
            applicationSupportDirectory: support
        )
        let secondContext = ModelContext(secondContainer)

        XCTAssertEqual(try secondContext.fetch(FetchDescriptor<LibraryEntry>()).count, firstLibraryCount)
        XCTAssertEqual(try secondContext.fetch(FetchDescriptor<EpisodeWatchEvent>()).count, firstEpisodeHistoryCount)
        XCTAssertEqual(try secondContext.fetch(FetchDescriptor<MovieWatchEvent>()).count, firstMovieHistoryCount)
        XCTAssertEqual(try WatchlistPersistence.sha256(ofStoreAt: legacyURL), sourceFingerprint)
        XCTAssertNoThrow(try WatchlistPersistence.makeContainer(applicationSupportDirectory: support))
    }

}
