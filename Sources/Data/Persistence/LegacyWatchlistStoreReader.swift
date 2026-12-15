import Foundation
import SwiftData

/// Opens the previous eight-entity SwiftData store without permitting writes.
/// The returned value is a validated, detached backup; the source database and
/// its SQLite sidecars are never copied, moved, deleted, or modified by us.
enum LegacyWatchlistStoreReader {
    enum ReaderError: LocalizedError {
        case missingStore(URL)

        var errorDescription: String? {
            switch self {
            case .missingStore(let url):
                return "Den äldre Watchlist-databasen hittades inte: \(url.path)"
            }
        }
    }

    static func makeBackup(from storeURL: URL, exportedAt: Date = .now) throws -> WatchlistBackup {
        guard FileManager.default.fileExists(atPath: storeURL.path) else {
            throw ReaderError.missingStore(storeURL)
        }

        // This is the exact eight-model set used before CachedNextEpisode was
        // introduced in the new private store.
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

        // Use the default configuration name, matching the old app's
        // implicit .modelContainer(for:) configuration.
        let configuration = ModelConfiguration(
            schema: legacySchema,
            url: storeURL,
            allowsSave: false,
            cloudKitDatabase: .none
        )
        // Limit the lifetime of SwiftData's container and context to this
        // closure so SQLite handles are released before the detached value
        // leaves the reader and callers can safely clean up temporary stores.
        let backup: WatchlistBackup = try {
            let container = try ModelContainer(
                for: legacySchema,
                configurations: [configuration]
            )
            let context = ModelContext(container)
            let backup = try WatchlistBackupService.makeBackup(from: context, exportedAt: exportedAt)
            try backup.validate()
            return backup
        }()
        return backup
    }
}
