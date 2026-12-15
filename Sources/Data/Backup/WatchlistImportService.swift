import Foundation
import SwiftData

struct WatchlistImportPreview: Sendable {
    let newLibraryItems: Int
    let matchingLibraryItems: Int
    let localOnlyLibraryItems: Int
    let newEpisodeStates: Int
    let newHistoryEvents: Int
    let newMovieHistoryEvents: Int
    let newImportedWorkRatings: Int
    let newCustomLists: Int
    let newCustomListItems: Int
    let newReminders: Int
}

enum WatchlistImportError: LocalizedError {
    case unsupportedVersion(Int)
    case missingCustomList(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version): "Backupversion \(version) stöds inte."
        case .missingCustomList(let id): "Listinnehåll saknar lista med ID \(id)."
        }
    }
}

@ModelActor
actor WatchlistImportDatabase {
    private func mediaIdentity(mediaKind: String, tmdbID: Int) -> String? {
        guard tmdbID > 0, let kind = MediaKind.fromStorageValue(mediaKind) else { return nil }
        return "\(kind.rawValue)-\(tmdbID)"
    }

    private func listItemIdentity(listID: String, mediaKind: String, tmdbID: Int) -> String? {
        guard let identity = mediaIdentity(mediaKind: mediaKind, tmdbID: tmdbID) else { return nil }
        return "\(listID)::\(identity)"
    }

    private func reminderIdentity(mediaKind: String, tmdbID: Int) -> String? {
        mediaIdentity(mediaKind: mediaKind, tmdbID: tmdbID)
    }

    /// Returns only reminder identities absent from the local store before an additive import.
    func preview(_ backup: WatchlistBackup) throws -> WatchlistImportPreview {
        try backup.validate()
        let library = try modelContext.fetch(FetchDescriptor<LibraryEntry>())
        let episodeStates = try modelContext.fetch(FetchDescriptor<EpisodeProgress>())
        let history = try modelContext.fetch(FetchDescriptor<EpisodeWatchEvent>())
        let movieHistory = try modelContext.fetch(FetchDescriptor<MovieWatchEvent>())
        let importedRatings = try modelContext.fetch(FetchDescriptor<ImportedWorkRating>())
        let lists = try modelContext.fetch(FetchDescriptor<CustomList>())
        let listItems = try modelContext.fetch(FetchDescriptor<CustomListItem>())
        let reminders = try modelContext.fetch(FetchDescriptor<PremiereReminder>())

        let existingLibrary = Set(library.compactMap { mediaIdentity(mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) })
        let incomingLibrary = Set(backup.library.compactMap { mediaIdentity(mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) })
        let existingState = Set(episodeStates.map(\.stableID))
        let existingHistory = Set(history.map(\.id))
        let existingMovieHistory = Set(movieHistory.map(\.id))
        let existingImportedRatings = Set(importedRatings.map(\.stableID))
        let existingLists = Set(lists.map(\.id))
        let existingListItems = Set(listItems.compactMap { listItemIdentity(listID: $0.listID, mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) })
        let existingReminders = Set(reminders.compactMap { reminderIdentity(mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) })

        return WatchlistImportPreview(
            newLibraryItems: backup.library.filter { !existingLibrary.contains(mediaIdentity(mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) ?? "") }.count,
            matchingLibraryItems: backup.library.filter { existingLibrary.contains(mediaIdentity(mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) ?? "") }.count,
            localOnlyLibraryItems: existingLibrary.subtracting(incomingLibrary).count,
            newEpisodeStates: backup.episodeProgress.filter { !existingState.contains($0.stableID) }.count,
            newHistoryEvents: backup.episodeHistory.filter { !existingHistory.contains($0.id) }.count,
            newMovieHistoryEvents: (backup.movieHistory ?? []).filter { !existingMovieHistory.contains($0.id) }.count,
            newImportedWorkRatings: (backup.importedWorkRatings ?? []).filter { !existingImportedRatings.contains($0.stableID) }.count,
            newCustomLists: backup.customLists.filter { !existingLists.contains($0.id) }.count,
            newCustomListItems: backup.customListItems.filter { !existingListItems.contains(listItemIdentity(listID: $0.listID, mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) ?? "") }.count,
            newReminders: backup.premiereReminders.filter { !existingReminders.contains(reminderIdentity(mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) ?? "") }.count
        )
    }

    /// Ordinary imports are additive. Recovery mode reconciles matching records from the verified legacy snapshot.
    func merge(_ backup: WatchlistBackup, replacingExistingRecords: Bool = false) throws -> WatchlistImportPreview {
        try backup.validate()
        var summary: WatchlistImportPreview!
        try modelContext.transaction {
        let library = try modelContext.fetch(FetchDescriptor<LibraryEntry>())
        let states = try modelContext.fetch(FetchDescriptor<EpisodeProgress>())
        let history = try modelContext.fetch(FetchDescriptor<EpisodeWatchEvent>())
        let movieHistory = try modelContext.fetch(FetchDescriptor<MovieWatchEvent>())
        let importedRatings = try modelContext.fetch(FetchDescriptor<ImportedWorkRating>())
        let lists = try modelContext.fetch(FetchDescriptor<CustomList>())
        let listItems = try modelContext.fetch(FetchDescriptor<CustomListItem>())
        let reminders = try modelContext.fetch(FetchDescriptor<PremiereReminder>())

        let libraryByID = Dictionary(library.compactMap { entry in
            mediaIdentity(mediaKind: entry.mediaKind, tmdbID: entry.tmdbID).map { ($0, entry) }
        }, uniquingKeysWith: { first, _ in first })
        let statesByID = Dictionary(states.map { ($0.stableID, $0) }, uniquingKeysWith: { first, _ in first })
        let historyByID = Dictionary(history.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let movieHistoryByID = Dictionary(movieHistory.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let importedRatingsByID = Dictionary(importedRatings.map { ($0.stableID, $0) }, uniquingKeysWith: { first, _ in first })
        let listsByID = Dictionary(lists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let listItemsByID = Dictionary(listItems.compactMap { entry in
            listItemIdentity(listID: entry.listID, mediaKind: entry.mediaKind, tmdbID: entry.tmdbID).map { ($0, entry) }
        }, uniquingKeysWith: { first, _ in first })
        let remindersByID = Dictionary(reminders.compactMap { value in
            reminderIdentity(mediaKind: value.mediaKind, tmdbID: value.tmdbID).map { ($0, value) }
        }, uniquingKeysWith: { first, _ in first })
        let stateIDs = Set(statesByID.keys)
        let historyIDs = Set(historyByID.keys)
        let movieHistoryIDs = Set(movieHistoryByID.keys)
        let importedRatingIDs = Set(importedRatingsByID.keys)
        let listIDs = Set(listsByID.keys)
        let listItemIDs = Set(listItemsByID.keys)
        let reminderIDs = Set(remindersByID.keys)

        let existingLibraryIDs = Set(libraryByID.keys)
        let incomingLibraryIDs = Set(backup.library.compactMap { mediaIdentity(mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) })
        summary = WatchlistImportPreview(
            newLibraryItems: backup.library.filter { !existingLibraryIDs.contains(mediaIdentity(mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) ?? "") }.count,
            matchingLibraryItems: backup.library.filter { existingLibraryIDs.contains(mediaIdentity(mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) ?? "") }.count,
            localOnlyLibraryItems: existingLibraryIDs.subtracting(incomingLibraryIDs).count,
            newEpisodeStates: backup.episodeProgress.filter { !stateIDs.contains($0.stableID) }.count,
            newHistoryEvents: backup.episodeHistory.filter { !historyIDs.contains($0.id) }.count,
            newMovieHistoryEvents: (backup.movieHistory ?? []).filter { !movieHistoryIDs.contains($0.id) }.count,
            newImportedWorkRatings: (backup.importedWorkRatings ?? []).filter { !importedRatingIDs.contains($0.stableID) }.count,
            newCustomLists: backup.customLists.filter { !listIDs.contains($0.id) }.count,
            newCustomListItems: backup.customListItems.filter { !listItemIDs.contains(listItemIdentity(listID: $0.listID, mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) ?? "") }.count,
            newReminders: backup.premiereReminders.filter { !reminderIDs.contains(reminderIdentity(mediaKind: $0.mediaKind, tmdbID: $0.tmdbID) ?? "") }.count
        )

        if replacingExistingRecords {
            for record in backup.library {
                guard let identity = mediaIdentity(mediaKind: record.mediaKind, tmdbID: record.tmdbID),
                      let entry = libraryByID[identity] else { continue }
                entry.tmdbID = record.tmdbID
                entry.mediaKind = record.mediaKind
                entry.title = record.title
                entry.overview = record.overview
                entry.posterPath = record.posterPath
                entry.backdropPath = record.backdropPath
                entry.releaseDate = record.releaseDate
                entry.voteAverage = record.voteAverage
                entry.statusRawValue = record.statusRawValue
                entry.dateAdded = record.dateAdded
                entry.dateUpdated = record.dateUpdated
                entry.isFavorite = record.isFavorite
                entry.personalRating = record.personalRating
                entry.personalNotes = record.personalNotes
                entry.episodeTotalCount = record.episodeTotalCount
                entry.nextEpisodeTitle = record.nextEpisodeTitle
                entry.nextEpisodeCode = record.nextEpisodeCode
                entry.nextEpisodeAirDate = record.nextEpisodeAirDate
            }

            for record in backup.episodeProgress {
                guard let value = statesByID[record.stableID] else { continue }
                value.seriesID = record.seriesID
                value.seasonNumber = record.seasonNumber
                value.episodeNumber = record.episodeNumber
                value.episodeID = record.episodeID
                value.episodeTitle = record.episodeTitle
                value.airDate = record.airDate
                value.isWatched = record.isWatched
                value.watchedAt = record.watchedAt
                value.dateUpdated = record.dateUpdated
            }

            for record in backup.episodeHistory {
                guard let value = historyByID[record.id] else { continue }
                value.seriesID = record.seriesID
                value.episodeID = record.episodeID
                value.seasonNumber = record.seasonNumber
                value.episodeNumber = record.episodeNumber
                value.episodeTitle = record.episodeTitle
                value.watchedAt = record.watchedAt
                value.sourceRawValue = record.sourceRawValue
            }

            for record in backup.movieHistory ?? [] {
                guard let value = movieHistoryByID[record.id] else { continue }
                value.tmdbID = record.tmdbID
                value.title = record.title
                value.posterPath = record.posterPath
                value.watchedAt = record.watchedAt
                value.sourceRawValue = record.sourceRawValue
            }

            for record in backup.importedWorkRatings ?? [] {
                guard let value = importedRatingsByID[record.stableID] else { continue }
                value.kind = record.kind
                value.tmdbID = record.tmdbID
                value.seriesID = record.seriesID
                value.seasonNumber = record.seasonNumber
                value.episodeNumber = record.episodeNumber
                value.title = record.title
                value.score = record.score
                value.review = record.review
                value.isSpoiler = record.isSpoiler
                value.createdAt = record.createdAt
            }

            for record in backup.customLists {
                guard let value = listsByID[record.id] else { continue }
                value.name = record.name
                value.createdAt = record.createdAt
                value.updatedAt = record.updatedAt
            }

            for record in backup.customListItems {
                guard let identity = listItemIdentity(listID: record.listID, mediaKind: record.mediaKind, tmdbID: record.tmdbID),
                      let value = listItemsByID[identity] else { continue }
                value.listID = record.listID
                value.mediaStableID = record.mediaStableID
                value.tmdbID = record.tmdbID
                value.mediaKind = record.mediaKind
                value.title = record.title
                value.overview = record.overview
                value.posterPath = record.posterPath
                value.backdropPath = record.backdropPath
                value.releaseDate = record.releaseDate
                value.voteAverage = record.voteAverage
                value.dateAdded = record.dateAdded
            }

            for record in backup.premiereReminders {
                guard let identity = reminderIdentity(mediaKind: record.mediaKind, tmdbID: record.tmdbID),
                      let value = remindersByID[identity] else { continue }
                value.tmdbID = record.tmdbID
                value.mediaKind = record.mediaKind
                value.title = record.title
                value.premiereDate = record.premiereDate
                value.leadDays = record.leadDays
                // Keep the device-local identifier: it is the key used by
                // UNUserNotificationCenter for the already scheduled request.
                value.dateCreated = record.dateCreated
            }
        }

        for record in backup.library where libraryByID[mediaIdentity(mediaKind: record.mediaKind, tmdbID: record.tmdbID) ?? ""] == nil {
            let item = MediaItem(
                id: record.tmdbID,
                kind: MediaKind.fromStorageValue(record.mediaKind) ?? .movie,
                title: record.title,
                overview: record.overview,
                posterPath: record.posterPath,
                backdropPath: record.backdropPath,
                releaseDate: record.releaseDate,
                voteAverage: record.voteAverage
            )
            let entry = LibraryEntry(item: item, status: LibraryStatus(rawValue: record.statusRawValue) ?? .wantToWatch)
            entry.dateAdded = record.dateAdded
            entry.dateUpdated = record.dateUpdated
            entry.isFavorite = record.isFavorite
            entry.personalRating = record.personalRating
            entry.personalNotes = record.personalNotes
            entry.episodeTotalCount = record.episodeTotalCount
            entry.nextEpisodeTitle = record.nextEpisodeTitle
            entry.nextEpisodeCode = record.nextEpisodeCode
            entry.nextEpisodeAirDate = record.nextEpisodeAirDate
            modelContext.insert(entry)
        }

        for record in backup.episodeProgress where !stateIDs.contains(record.stableID) {
            let episode = TVEpisode(
                id: record.episodeID,
                name: record.episodeTitle,
                overview: "",
                episodeNumber: record.episodeNumber,
                seasonNumber: record.seasonNumber,
                airDate: record.airDate,
                runtime: nil,
                stillPath: nil,
                voteAverage: 0
            )
            let state = EpisodeProgress(seriesID: record.seriesID, episode: episode, isWatched: record.isWatched)
            state.watchedAt = record.watchedAt
            state.dateUpdated = record.dateUpdated
            modelContext.insert(state)
        }

        for record in backup.episodeHistory where !historyIDs.contains(record.id) {
            let event = EpisodeWatchEvent(
                id: record.id,
                seriesID: record.seriesID,
                episodeID: record.episodeID,
                seasonNumber: record.seasonNumber,
                episodeNumber: record.episodeNumber,
                episodeTitle: record.episodeTitle,
                watchedAt: record.watchedAt,
                source: record.sourceRawValue
            )
            modelContext.insert(event)
        }

        for record in (backup.movieHistory ?? []) where !movieHistoryIDs.contains(record.id) {
            modelContext.insert(MovieWatchEvent(
                id: record.id,
                tmdbID: record.tmdbID,
                title: record.title,
                posterPath: record.posterPath,
                watchedAt: record.watchedAt,
                source: record.sourceRawValue
            ))
        }

        for record in (backup.importedWorkRatings ?? []) where !importedRatingIDs.contains(record.stableID) {
            modelContext.insert(ImportedWorkRating(
                stableID: record.stableID, kind: record.kind, tmdbID: record.tmdbID,
                seriesID: record.seriesID, seasonNumber: record.seasonNumber,
                episodeNumber: record.episodeNumber, title: record.title, score: record.score,
                review: record.review, isSpoiler: record.isSpoiler, createdAt: record.createdAt
            ))
        }

        for record in backup.customLists where !listIDs.contains(record.id) {
            let list = CustomList(id: record.id, name: record.name, createdAt: record.createdAt, updatedAt: record.updatedAt)
            modelContext.insert(list)
        }

        let allListIDs = Set(lists.map(\.id)).union(backup.customLists.map(\.id))
        for record in backup.customListItems where !listItemIDs.contains(listItemIdentity(listID: record.listID, mediaKind: record.mediaKind, tmdbID: record.tmdbID) ?? "") {
            guard allListIDs.contains(record.listID) else {
                throw WatchlistImportError.missingCustomList(record.listID)
            }
            let item = MediaItem(
                id: record.tmdbID,
                kind: MediaKind.fromStorageValue(record.mediaKind) ?? .movie,
                title: record.title,
                overview: record.overview,
                posterPath: record.posterPath,
                backdropPath: record.backdropPath,
                releaseDate: record.releaseDate,
                voteAverage: record.voteAverage
            )
            let membership = CustomListItem(listID: record.listID, item: item)
            membership.dateAdded = record.dateAdded
            modelContext.insert(membership)
        }

        for record in backup.premiereReminders where !reminderIDs.contains(reminderIdentity(mediaKind: record.mediaKind, tmdbID: record.tmdbID) ?? "") {
            let reminder = PremiereReminder(
                stableID: record.stableID,
                tmdbID: record.tmdbID,
                mediaKind: record.mediaKind,
                title: record.title,
                premiereDate: record.premiereDate,
                leadDays: record.leadDays,
                notificationID: record.notificationID,
                dateCreated: record.dateCreated
            )
            modelContext.insert(reminder)
        }

        }
        return summary
    }
}


@MainActor
enum WatchlistImportService {
    /// Every reminder included in an imported backup must be rescheduled.
    /// Existing records may have a changed premiere date or lead time, while
    /// the device-local notification identifier remains stable. Adding a
    /// request with that identifier replaces the previous pending request.
    /// Include the stored legacy identity too, so pre-migration "tv-" records
    /// are found after their canonical backup record has been merged.
    static func reminderIDsToSchedule(from backup: WatchlistBackup, existingReminderIDs: Set<String>) -> Set<String> {
        func canonicalIdentity(_ stableID: String) -> String {
            guard stableID.hasPrefix("tv-") else { return stableID }
            return "television-" + stableID.dropFirst("tv-".count)
        }
        let existingByCanonicalID = Dictionary(
            existingReminderIDs.map { (canonicalIdentity($0), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return Set(backup.premiereReminders.flatMap { reminder in
            [reminder.stableID, existingByCanonicalID[canonicalIdentity(reminder.stableID)]].compactMap { $0 }
        })
    }

    static func preview(_ backup: WatchlistBackup, in context: ModelContext) async throws -> WatchlistImportPreview {
        let database = WatchlistImportDatabase(modelContainer: context.container)
        return try await database.preview(backup)
    }

    static func merge(
        _ backup: WatchlistBackup,
        into context: ModelContext,
        replacingExistingLibraryRecords: Bool = false
    ) async throws -> WatchlistImportPreview {
        let database = WatchlistImportDatabase(modelContainer: context.container)
        return try await database.merge(
            backup,
            replacingExistingRecords: replacingExistingLibraryRecords
        )
    }
}
