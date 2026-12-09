import Foundation
import SwiftData

/// Owns the on-device SwiftData store for Watchlist.
///
/// The store lives in Watchlist's Application Support directory rather than
/// relying on SwiftData's implicit default location. No App Group or shared
/// container is used.
enum WatchlistPersistence {
    static let storeDirectoryName = "Watchlist"
    static let storeFileName = "Watchlist.store"
    static let legacyDefaultStoreFileName = "default.store"

    enum PersistenceStartupError: LocalizedError {
        case legacyStoreRequiresMigration(URL)

        var errorDescription: String? {
            switch self {
            case .legacyStoreRequiresMigration(let url):
                return "En äldre Watchlist-databas hittades på \(url.path). Den har lämnats orörd. Appen startar inte en tom privat databas innan en säker migrering har genomförts."
            }
        }
    }

    static func makeContainer(applicationSupportDirectory: URL? = nil) throws -> ModelContainer {
        let schema = Schema([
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

        let applicationSupport: URL
        if let applicationSupportDirectory {
            applicationSupport = applicationSupportDirectory
        } else {
            applicationSupport = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
        }

        let storeDirectory = applicationSupport.appendingPathComponent(
            storeDirectoryName,
            isDirectory: true
        )
        let storeURL = storeDirectory.appendingPathComponent(storeFileName)
        let legacyStoreURL = applicationSupport.appendingPathComponent(legacyDefaultStoreFileName)

        // The previous app used SwiftData's implicit default location. If that
        // database is present but the new private store is not, refuse to create
        // an apparently empty library. Keep every legacy file untouched until
        // a schema-aware migration has been implemented and verified.
        if !FileManager.default.fileExists(atPath: storeURL.path),
           FileManager.default.fileExists(atPath: legacyStoreURL.path) {
            throw PersistenceStartupError.legacyStoreRequiresMigration(legacyStoreURL)
        }

        try FileManager.default.createDirectory(
            at: storeDirectory,
            withIntermediateDirectories: true
        )

        let configuration = ModelConfiguration(
            "WatchlistStore",
            schema: schema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )

        return try ModelContainer(
            for: schema,
            configurations: [configuration]
        )
    }
}
