import CryptoKit
import Foundation
import SwiftData

/// Owns Watchlist's private on-device database and protects legacy data during migration.
enum WatchlistPersistence {
    static let storeDirectoryName = "Watchlist"
    static let storeFileName = "Watchlist.store"
    static let legacyDefaultStoreFileName = "default.store"
    static let migrationMarkerFileName = ".watchlist-migration-complete"

    private struct MigrationManifest: Codable {
        let manifestVersion: Int
        let sourceFileName: String
        let sourceSHA256: String
        let completedAt: Date

        static let currentVersion = 1
    }

    enum PersistenceStartupError: LocalizedError {
        case legacyStoreRequiresMigration(URL)
        case migrationManifestInvalid(URL)

        var errorDescription: String? {
            switch self {
            case .legacyStoreRequiresMigration(let url):
                return "An existing Watchlist database was found at \(url.path). It has not been changed. Watchlist will not open a new empty database until the existing library has been migrated and verified."
            case .migrationManifestInvalid(let url):
                return "The previous migration record does not match the existing Watchlist database at \(url.path). The original database has not been changed. Recovery is required before Watchlist can open its private database."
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

        if FileManager.default.fileExists(atPath: legacyURL.path) {
            guard FileManager.default.fileExists(atPath: markerURL.path),
                  FileManager.default.fileExists(atPath: privateStoreURL.path) else {
                throw PersistenceStartupError.legacyStoreRequiresMigration(legacyURL)
            }
            do {
                let manifestData = try Data(contentsOf: markerURL)
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                let manifest = try decoder.decode(MigrationManifest.self, from: manifestData)
                guard manifest.manifestVersion == MigrationManifest.currentVersion,
                      manifest.sourceFileName == legacyURL.lastPathComponent,
                      manifest.sourceSHA256 == (try sha256(ofStoreAt: legacyURL)) else {
                    throw PersistenceStartupError.migrationManifestInvalid(legacyURL)
                }
            } catch let error as PersistenceStartupError {
                throw error
            } catch {
                throw PersistenceStartupError.migrationManifestInvalid(legacyURL)
            }
        }

        return try makePrivateContainer(applicationSupportDirectory: support)
    }

    /// Rebuilds only an unverified destination. The legacy source is never deleted or written.
    static func makeMigrationDestinationContainer(applicationSupportDirectory: URL) throws -> ModelContainer {
        let directory = applicationSupportDirectory.appendingPathComponent(
            storeDirectoryName,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Remove only known SwiftData store files. Preserve unrelated files that may
        // have been placed in this application-owned directory by another feature.
        for fileName in [storeFileName, storeFileName + "-wal", storeFileName + "-shm", storeFileName + "-journal"] {
            let fileURL = directory.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
        }
        return try makePrivateContainer(applicationSupportDirectory: applicationSupportDirectory)
    }

    /// Removes any previous completion manifest before a retry mutates the destination.
    /// If the retry fails, startup remains blocked instead of trusting a stale marker.
    static func invalidateMigrationManifest(applicationSupportDirectory: URL) throws {
        let markerURL = applicationSupportDirectory.appendingPathComponent(migrationMarkerFileName)
        if FileManager.default.fileExists(atPath: markerURL.path) {
            try FileManager.default.removeItem(at: markerURL)
        }
    }

    static func markMigrationComplete(
        applicationSupportDirectory: URL,
        sourceSHA256: String
    ) throws {
        let legacyURL = legacyStoreURL(applicationSupportDirectory: applicationSupportDirectory)
        let manifest = MigrationManifest(
            manifestVersion: MigrationManifest.currentVersion,
            sourceFileName: legacyURL.lastPathComponent,
            sourceSHA256: sourceSHA256,
            completedAt: .now
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(manifest)
        let markerURL = applicationSupportDirectory.appendingPathComponent(migrationMarkerFileName)
        try data.write(to: markerURL, options: .atomic)
    }

    /// Fingerprints the SQLite store and persistent sidecars. The WAL can contain
    /// committed records that have not yet been checkpointed into the main file.
    static func sha256(ofStoreAt storeURL: URL) throws -> String {
        let fileManager = FileManager.default
        let persistentFiles = [
            storeURL,
            URL(fileURLWithPath: storeURL.path + "-wal"),
            URL(fileURLWithPath: storeURL.path + "-journal")
        ]
        var hasher = SHA256()
        for fileURL in persistentFiles {
            hasher.update(data: Data((fileURL.lastPathComponent + "\0").utf8))
            guard fileManager.fileExists(atPath: fileURL.path) else {
                hasher.update(data: Data([0]))
                continue
            }
            hasher.update(data: Data([1]))
            let handle = try FileHandle(forReadingFrom: fileURL)
            defer { try? handle.close() }
            while true {
                guard let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty else { break }
                hasher.update(data: chunk)
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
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
