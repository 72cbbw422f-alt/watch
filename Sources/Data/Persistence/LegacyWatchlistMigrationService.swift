import Foundation
import SwiftData

/// Performs the one-time legacy migration without ever writing to the source store.
/// The destination can be reused after an interrupted attempt because imports are additive.
@MainActor
enum LegacyWatchlistMigrationService {
    enum MigrationError: LocalizedError {
        case verificationFailed(String)

        var errorDescription: String? {
            switch self {
            case .verificationFailed(let collection):
                return "Verifieringen misslyckades för \(collection). Originaldatabasen har lämnats orörd och migreringen är inte markerad som klar."
            }
        }
    }

    static func migrate(applicationSupportDirectory: URL) async throws -> ModelContainer {
        let legacyURL = applicationSupportDirectory
            .appendingPathComponent(WatchlistPersistence.legacyDefaultStoreFileName)
        let backup = try LegacyWatchlistStoreReader.makeBackup(from: legacyURL)
        try backup.validate()

        let destination = try WatchlistPersistence.makeMigrationDestinationContainer(
            applicationSupportDirectory: applicationSupportDirectory
        )
        let importContext = ModelContext(destination)

        // The importer is additive and idempotent: a retry after interruption
        // skips identities already written in the destination.
        _ = try await WatchlistImportService.merge(backup, into: importContext)

        // Verify through a fresh context after the import actor has committed.
        // This avoids relying on the import context's in-memory registered models.
        let verificationContext = ModelContext(destination)
        try verify(backup, in: verificationContext)

        // Deliberately the final operation: startup remains blocked until every
        // imported identity has been confirmed in the destination.
        try WatchlistPersistence.markMigrationComplete(
            applicationSupportDirectory: applicationSupportDirectory
        )
        return destination
    }

    private static func verify(_ backup: WatchlistBackup, in context: ModelContext) throws {
        let library = try context.fetch(FetchDescriptor<LibraryEntry>())
        let progress = try context.fetch(FetchDescriptor<EpisodeProgress>())
        let episodeHistory = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())
        let movieHistory = try context.fetch(FetchDescriptor<MovieWatchEvent>())
        let ratings = try context.fetch(FetchDescriptor<ImportedWorkRating>())
        let lists = try context.fetch(FetchDescriptor<CustomList>())
        let listItems = try context.fetch(FetchDescriptor<CustomListItem>())
        let reminders = try context.fetch(FetchDescriptor<PremiereReminder>())

        guard Set(library.map(\.stableID)).isSuperset(of: Set(backup.library.map(\.stableID))) else {
            throw MigrationError.verificationFailed("biblioteket")
        }
        guard Set(progress.map(\.stableID)).isSuperset(of: Set(backup.episodeProgress.map(\.stableID))) else {
            throw MigrationError.verificationFailed("avsnittsprogress")
        }
        guard Set(episodeHistory.map(\.id)).isSuperset(of: Set(backup.episodeHistory.map(\.id))) else {
            throw MigrationError.verificationFailed("avsnittshistoriken")
        }
        guard Set(movieHistory.map(\.id)).isSuperset(of: Set((backup.movieHistory ?? []).map(\.id))) else {
            throw MigrationError.verificationFailed("filmhistoriken")
        }
        guard Set(ratings.map(\.stableID)).isSuperset(of: Set((backup.importedWorkRatings ?? []).map(\.stableID))) else {
            throw MigrationError.verificationFailed("importerade betyg")
        }
        guard Set(lists.map(\.id)).isSuperset(of: Set(backup.customLists.map(\.id))) else {
            throw MigrationError.verificationFailed("egna listor")
        }
        guard Set(listItems.map(\.stableID)).isSuperset(of: Set(backup.customListItems.map(\.stableID))) else {
            throw MigrationError.verificationFailed("listinnehåll")
        }
        guard Set(reminders.map(\.stableID)).isSuperset(of: Set(backup.premiereReminders.map(\.stableID))) else {
            throw MigrationError.verificationFailed("premiärpåminnelser")
        }
    }
}
