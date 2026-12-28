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
        let configuration = ModelConfiguration(
            schema: schema(),
            url: legacyURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema(), configurations: [configuration])
        let context = ModelContext(container)
        let entry = LibraryEntry(item: mediaItem(id: 42, title: title))
        entry.personalNotes = "Keep this note"
        entry.isFavorite = true
        entry.personalRating = 9
        context.insert(entry)
        try context.save()
    }

    private func createIncompleteDestination(in supportDirectory: URL) throws {
        let container = try WatchlistPersistence.makeMigrationDestinationContainer(
            applicationSupportDirectory: supportDirectory
        )
        let context = ModelContext(container)
        context.insert(LibraryEntry(item: mediaItem(id: 42, title: "Incomplete stale destination")))
        try context.save()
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
        let originalBytes = try Data(contentsOf: legacyURL)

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
        XCTAssertEqual(try Data(contentsOf: legacyURL), originalBytes)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: support.appendingPathComponent(WatchlistPersistence.migrationMarkerFileName).path
            )
        )
        XCTAssertEqual(
            WatchlistPersistence.storeURL(applicationSupportDirectory: support).lastPathComponent,
            "Watchlist.store"
        )
    }

    func testRetryRebuildsAnIncompleteDestinationFromTheUntouchedLegacySource() async throws {
        let support = try makeSupportDirectory()
        defer { try? FileManager.default.removeItem(at: support) }
        try createLegacyStore(in: support)
        try createIncompleteDestination(in: support)

        let migratedContainer = try await LegacyWatchlistMigrationService.migrate(
            applicationSupportDirectory: support
        )
        let context = ModelContext(migratedContainer)
        let entries = try context.fetch(FetchDescriptor<LibraryEntry>())

        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.title, "Original library title")
        XCTAssertEqual(entries.first?.personalNotes, "Keep this note")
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
}
