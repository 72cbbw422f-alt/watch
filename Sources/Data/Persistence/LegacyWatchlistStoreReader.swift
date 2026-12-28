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

    static func makeBackup(from storeURL: URL, exportedAt: Date = .now) throws -> WatchlistBackup {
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

        let backup: WatchlistBackup = try {
            let container = try ModelContainer(for: legacySchema, configurations: [configuration])
            let context = ModelContext(container)
            let backup = try WatchlistBackupService.makeBackup(from: context, exportedAt: exportedAt)
            try backup.validate()
            return backup
        }()
        return backup
    }
}
