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
    static let migrationMarkerFileName = ".watchlist-migration-complete"

    enum PersistenceStartupError: LocalizedError {
        case legacyStoreRequiresMigration(URL)

        var errorDescription: String? {
            switch self {
            case .legacyStoreRequiresMigration(let url):
                return "A legacy Watchlist database was found at \(url.path). It has been left untouched. The app will not create an empty private database until a safe migration has been completed."
            }
        }
    }

    static func markMigrationComplete(applicationSupportDirectory: URL) throws {
        let markerURL = applicationSupportDirectory.appendingPathComponent(migrationMarkerFileName)
        try Data("Watchlist legacy migration verified".utf8).write(to: markerURL, options: .atomic)
    }

    static func makeContainer(applicationSupportDirectory: URL? = nil) throws -> ModelContainer {
        try makeContainer(
            applicationSupportDirectory: applicationSupportDirectory,
            allowingLegacyMigration: false
        )
    }

    static func makeMigrationDestinationContainer(applicationSupportDirectory: URL) throws -> ModelContainer {
        try makeContainer(
            applicationSupportDirectory: applicationSupportDirectory,
            allowingLegacyMigration: true
        )
    }

    private static func makeContainer(
        applicationSupportDirectory: URL?,
        allowingLegacyMigration: Bool
    ) throws -> ModelContainer {
        let schemaStart = ProcessInfo.processInfo.systemUptime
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
        WatchlistPerformanceLog.measure("startup.persistence.schema_ready", since: schemaStart)

        let pathsStart = ProcessInfo.processInfo.systemUptime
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

        // A private store may have been created by an interrupted migration,
        // so its existence alone does not prove that legacy records were restored.
        // Only a completion marker written after import and verification releases
        // this guard. The legacy source is never modified here.
        let migrationMarkerURL = applicationSupport.appendingPathComponent(migrationMarkerFileName)
        if !allowingLegacyMigration,
           FileManager.default.fileExists(atPath: legacyStoreURL.path),
           (!FileManager.default.fileExists(atPath: migrationMarkerURL.path) ||
            !FileManager.default.fileExists(atPath: storeURL.path)) {
            throw PersistenceStartupError.legacyStoreRequiresMigration(legacyStoreURL)
        }

        try FileManager.default.createDirectory(
            at: storeDirectory,
            withIntermediateDirectories: true
        )
        WatchlistPerformanceLog.measure("startup.persistence.paths_ready", since: pathsStart)

        let configuration = ModelConfiguration(
            "WatchlistStore",
            schema: schema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )

        let containerStart = ProcessInfo.processInfo.systemUptime
        let container = try ModelContainer(
            for: schema,
            configurations: [configuration]
        )
        WatchlistPerformanceLog.measure("startup.persistence.container_created", since: containerStart)
        return container
    }
}
