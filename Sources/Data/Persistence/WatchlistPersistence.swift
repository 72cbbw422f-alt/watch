import Foundation
import SwiftData

/// Owns Watchlist's private on-device database and protects legacy data during migration.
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
                return "An existing Watchlist database was found at \(url.path). It has not been changed. Watchlist will not open a new empty database until the existing library has been migrated and verified."
            }
        }
    }

    static func applicationSupportDirectory() throws -> URL {
        try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
    }

    static func storeURL(applicationSupportDirectory: URL) -> URL {
        applicationSupportDirectory
            .appendingPathComponent(storeDirectoryName, isDirectory: true)
            .appendingPathComponent(storeFileName)
    }

    static func legacyStoreURL(applicationSupportDirectory: URL) -> URL {
        applicationSupportDirectory.appendingPathComponent(legacyDefaultStoreFileName)
    }

    static func makeContainer(applicationSupportDirectory: URL? = nil) throws -> ModelContainer {
        let support: URL
        if let applicationSupportDirectory {
            support = applicationSupportDirectory
        } else {
            support = try self.applicationSupportDirectory()
        }
        let privateStoreURL = storeURL(applicationSupportDirectory: support)
        let legacyURL = legacyStoreURL(applicationSupportDirectory: support)
        let markerURL = support.appendingPathComponent(migrationMarkerFileName)

        if FileManager.default.fileExists(atPath: legacyURL.path),
           (!FileManager.default.fileExists(atPath: markerURL.path) ||
            !FileManager.default.fileExists(atPath: privateStoreURL.path)) {
            throw PersistenceStartupError.legacyStoreRequiresMigration(legacyURL)
        }

        return try makePrivateContainer(applicationSupportDirectory: support)
    }

    /// Rebuilds only an unverified destination. The legacy source is never deleted or written.
    static func makeMigrationDestinationContainer(applicationSupportDirectory: URL) throws -> ModelContainer {
        let markerURL = applicationSupportDirectory.appendingPathComponent(migrationMarkerFileName)
        guard !FileManager.default.fileExists(atPath: markerURL.path) else {
            throw PersistenceStartupError.legacyStoreRequiresMigration(
                legacyStoreURL(applicationSupportDirectory: applicationSupportDirectory)
            )
        }

        let directory = applicationSupportDirectory.appendingPathComponent(
            storeDirectoryName,
            isDirectory: true
        )
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        return try makePrivateContainer(applicationSupportDirectory: applicationSupportDirectory)
    }

    static func markMigrationComplete(applicationSupportDirectory: URL) throws {
        let markerURL = applicationSupportDirectory.appendingPathComponent(migrationMarkerFileName)
        try Data("Watchlist legacy migration verified".utf8).write(to: markerURL, options: .atomic)
    }

    private static func makePrivateContainer(applicationSupportDirectory: URL) throws -> ModelContainer {
        let schema = Schema([
            LibraryEntry.self,
            EpisodeProgress.self,
            EpisodeWatchEvent.self,
            MovieWatchEvent.self,
            ImportedWorkRating.self,
            PremiereReminder.self,
            CustomList.self,
            CustomListItem.self
        ])
        let directory = applicationSupportDirectory.appendingPathComponent(
            storeDirectoryName,
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let configuration = ModelConfiguration(
            "WatchlistStore",
            schema: schema,
            url: storeURL(applicationSupportDirectory: applicationSupportDirectory),
            allowsSave: true,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
