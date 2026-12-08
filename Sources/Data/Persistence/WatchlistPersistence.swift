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
        try FileManager.default.createDirectory(
            at: storeDirectory,
            withIntermediateDirectories: true
        )

        let storeURL = storeDirectory.appendingPathComponent(storeFileName)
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
