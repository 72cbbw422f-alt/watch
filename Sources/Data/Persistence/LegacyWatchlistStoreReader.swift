import Foundation
import SwiftData

/// Reads the previous implicit SwiftData store without permitting writes.
enum LegacyWatchlistStoreReader {
    enum ReaderError: LocalizedError {
        case missingStore(URL)

        var errorDescription: String? {
            switch self {
            case .missingStore(let url):
                return "The existing Watchlist database could not be found at \(url.path)."
            }
        }
    }

    /// Compatibility path for synchronous test fixtures and callers that explicitly
    /// require a synchronous snapshot. Production recovery uses makeBackupOffMainActor.
    static func makeBackup(from storeURL: URL, exportedAt: Date = .now) throws -> WatchlistBackup {
        let container = try makeReadOnlyContainer(for: storeURL)
        let context = ModelContext(container)
        let backup = try WatchlistBackupService.makeBackup(from: context, exportedAt: exportedAt)
        try backup.validate()
        return backup
    }

    /// Performs SwiftData fetches on a dedicated model actor so a large legacy
    /// library does not monopolize the main actor during recovery.
    static func makeBackupOffMainActor(
        from storeURL: URL,
        exportedAt: Date = .now
    ) async throws -> WatchlistBackup {
        let container = try makeReadOnlyContainer(for: storeURL)
        let reader = LegacyWatchlistReadDatabase(modelContainer: container)
        return try await reader.makeBackup(exportedAt: exportedAt)
    }

    private static func makeReadOnlyContainer(for storeURL: URL) throws -> ModelContainer {
        guard FileManager.default.fileExists(atPath: storeURL.path) else {
            throw ReaderError.missingStore(storeURL)
        }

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
        let configuration = ModelConfiguration(
            schema: legacySchema,
            url: storeURL,
            allowsSave: false,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: legacySchema, configurations: [configuration])
    }
}

@ModelActor
actor LegacyWatchlistReadDatabase {
    func makeBackup(exportedAt: Date) throws -> WatchlistBackup {
        let backup = try WatchlistBackupService.makeBackup(from: modelContext, exportedAt: exportedAt)
        try backup.validate()
        return backup
    }
}
