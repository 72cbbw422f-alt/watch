import XCTest
import SwiftData
@testable import WATCHLIST

@MainActor
final class WatchlistPersistenceTests: XCTestCase {
    private func temporarySupportDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("watchlist-persistence-tests-\\(UUID().uuidString)", isDirectory: true)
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
}
