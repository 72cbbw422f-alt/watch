import XCTest
import SwiftData
@testable import WATCHLIST

@MainActor
final class WatchlistImportTests: XCTestCase {
    private func item(id: Int, title: String) -> MediaItem {
        MediaItem(
            id: id,
            kind: .movie,
            title: title,
            overview: "Imported description",
            posterPath: nil,
            backdropPath: nil,
            releaseDate: "2020-01-01",
            voteAverage: 7.5
        )
    }

    func testReminderSchedulingSelectionIncludesImportedReminderIDsForRescheduling() {
        let existingReminder = PremiereReminder(
            stableID: "movie-550", tmdbID: 550, mediaKind: MediaKind.movie.rawValue,
            title: "Fight Club", premiereDate: Date(timeIntervalSince1970: 1_900_000_000),
            leadDays: 1, notificationID: "premiere-movie-550", dateCreated: .now
        )
        let newReminder = PremiereReminder(
            stableID: "tv-1396", tmdbID: 1396, mediaKind: MediaKind.television.rawValue,
            title: "Breaking Bad", premiereDate: Date(timeIntervalSince1970: 1_900_000_000),
            leadDays: 7, notificationID: "premiere-tv-1396", dateCreated: .now
        )
        let backup = WatchlistBackup(
            library: [], episodeProgress: [], episodeHistory: [], customLists: [],
            customListItems: [],
            premiereReminders: [PremiereReminderRecord(existingReminder), PremiereReminderRecord(newReminder)]
        )

        let ids = WatchlistImportService.reminderIDsToSchedule(
            from: backup,
            existingReminderIDs: [existingReminder.stableID]
        )

        XCTAssertEqual(ids, Set([existingReminder.stableID, newReminder.stableID]))
    }

    func testRepeatedImportReschedulesExistingReminderIDs() {
        let reminder = PremiereReminder(
            stableID: "movie-550", tmdbID: 550, mediaKind: MediaKind.movie.rawValue,
            title: "Fight Club", premiereDate: Date(timeIntervalSince1970: 1_900_000_000),
            leadDays: 1, notificationID: "premiere-movie-550", dateCreated: .now
        )
        let backup = WatchlistBackup(
            library: [], episodeProgress: [], episodeHistory: [], customLists: [],
            customListItems: [],
            premiereReminders: [PremiereReminderRecord(reminder)]
        )

        let ids = WatchlistImportService.reminderIDsToSchedule(
            from: backup,
            existingReminderIDs: [reminder.stableID]
        )

        XCTAssertEqual(ids, Set([reminder.stableID]))
    }

    func testPreviewCountsNewAndMatchingLibraryRecords() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: LibraryEntry.self, EpisodeProgress.self,
            EpisodeWatchEvent.self, MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self, CustomListItem.self, PremiereReminder.self,
            configurations: configuration)
        let context = ModelContext(container)
        let existing = LibraryEntry(item: item(id: 1, title: "Existing"))
        context.insert(existing)
        try context.save()

        let incomingExisting = LibraryEntry(item: item(id: 1, title: "Backup title"))
        let incomingNew = LibraryEntry(item: item(id: 2, title: "New title"))
        let backup = WatchlistBackup(
            library: [LibraryRecord(incomingExisting), LibraryRecord(incomingNew)],
            episodeProgress: [], episodeHistory: [], customLists: [],
            customListItems: [], premiereReminders: []
        )

        let preview = try await WatchlistImportService.preview(backup, in: context)

        XCTAssertEqual(preview.newLibraryItems, 1)
        XCTAssertEqual(preview.matchingLibraryItems, 1)
        XCTAssertEqual(preview.localOnlyLibraryItems, 0)
    }

    func testMergeAddsNewItemsWithoutOverwritingExistingItems() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: LibraryEntry.self, EpisodeProgress.self,
            EpisodeWatchEvent.self, MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self, CustomListItem.self, PremiereReminder.self,
            configurations: configuration)
        let context = ModelContext(container)
        let existing = LibraryEntry(item: item(id: 1, title: "My original title"))
        existing.personalNotes = "Keep my notes"
        context.insert(existing)
        try context.save()

        let incomingExisting = LibraryEntry(item: item(id: 1, title: "Backup replacement"))
        incomingExisting.personalNotes = "Backup notes"
        let incomingNew = LibraryEntry(item: item(id: 2, title: "New title"))
        let backup = WatchlistBackup(
            library: [LibraryRecord(incomingExisting), LibraryRecord(incomingNew)],
            episodeProgress: [], episodeHistory: [], customLists: [],
            customListItems: [], premiereReminders: []
        )

        let summary = try await WatchlistImportService.merge(backup, into: context)
        let saved = try context.fetch(FetchDescriptor<LibraryEntry>())

        XCTAssertEqual(summary.newLibraryItems, 1)
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved.first(where: { $0.stableID == "movie-1" })?.title, "My original title")
        XCTAssertEqual(saved.first(where: { $0.stableID == "movie-1" })?.personalNotes, "Keep my notes")
        XCTAssertNotNil(saved.first(where: { $0.stableID == "movie-2" }))
    }

    func testPreviewCountsLocalOnlyItemsAndMergePreservesThem() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: LibraryEntry.self, EpisodeProgress.self,
            EpisodeWatchEvent.self, MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self, CustomListItem.self, PremiereReminder.self,
            configurations: configuration)
        let context = ModelContext(container)
        context.insert(LibraryEntry(item: item(id: 10, title: "Only on this device")))
        try context.save()

        let backup = WatchlistBackup(
            library: [LibraryRecord(LibraryEntry(item: item(id: 11, title: "From backup")))],
            episodeProgress: [], episodeHistory: [], customLists: [],
            customListItems: [], premiereReminders: []
        )

        let preview = try await WatchlistImportService.preview(backup, in: context)
        XCTAssertEqual(preview.localOnlyLibraryItems, 1)

        _ = try await WatchlistImportService.merge(backup, into: context)
        let saved = try context.fetch(FetchDescriptor<LibraryEntry>())
        XCTAssertEqual(saved.count, 2)
        XCTAssertNotNil(saved.first(where: { $0.stableID == "movie-10" }))
        XCTAssertNotNil(saved.first(where: { $0.stableID == "movie-11" }))
    }

    func testInvalidBackupIsRejectedBeforeAnyRecordsAreInserted() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: LibraryEntry.self, EpisodeProgress.self,
            EpisodeWatchEvent.self, MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self, CustomListItem.self, PremiereReminder.self,
            configurations: configuration)
        let context = ModelContext(container)

        let list = CustomList(id: "list-invalid", name: "Favoriter",
            createdAt: .now, updatedAt: .now)
        let movie = item(id: 550, title: "Fight Club")
        let membership = CustomListItem(listID: list.id, item: movie)
        let backup = WatchlistBackup(
            library: [LibraryRecord(LibraryEntry(item: item(id: 99, title: "Should not import")))],
            episodeProgress: [],
            episodeHistory: [],
            customLists: [CustomListRecord(list)],
            customListItems: [CustomListItemRecord(membership)],
            premiereReminders: []
        )
        let validJSON = String(decoding: try WatchlistBackupService.encode(backup), as: UTF8.self)
        let tamperedJSON = validJSON.replacingOccurrences(
            of: "list-invalid::movie-550",
            with: "list-invalid::movie-551"
        )
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let tamperedBackup = try decoder.decode(WatchlistBackup.self, from: Data(tamperedJSON.utf8))

        do {
            _ = try await WatchlistImportService.merge(tamperedBackup, into: context)
            XCTFail("Expected invalid backup to be rejected")
        } catch {
            // Expected validation failure.
        }
        XCTAssertTrue(try context.fetch(FetchDescriptor<LibraryEntry>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<CustomList>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<CustomListItem>()).isEmpty)
    }

    func testRepeatedImportIsIdempotent() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: LibraryEntry.self, EpisodeProgress.self,
            EpisodeWatchEvent.self, MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self, CustomListItem.self, PremiereReminder.self,
            configurations: configuration)
        let context = ModelContext(container)
        let viewedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let movieEvent = MovieWatchEvent(
            tmdbID: 22,
            title: "Once",
            watchedAt: viewedAt
        )
        let episode = TVEpisode(
            id: 101,
            name: "Pilot",
            overview: "",
            episodeNumber: 1,
            seasonNumber: 1,
            airDate: "2026-01-10",
            runtime: 45,
            stillPath: nil,
            voteAverage: 8
        )
        let episodeProgress = EpisodeProgress(seriesID: 1396, episode: episode, isWatched: true)
        let episodeEvent = EpisodeWatchEvent(
            id: UUID(),
            seriesID: 1396,
            episodeID: 101,
            seasonNumber: 1,
            episodeNumber: 1,
            episodeTitle: "Pilot",
            watchedAt: viewedAt,
            source: "manual"
        )
        let importedRating = ImportedWorkRating(
            stableID: "episode|101|1396|1|1|1700000000|9.5|Pilot|Great episode|false",
            kind: "episode", tmdbID: 101, seriesID: 1396, seasonNumber: 1,
            episodeNumber: 1, title: "Pilot", score: 9.5,
            review: "Great episode", isSpoiler: false, createdAt: viewedAt
        )
        let backup = WatchlistBackup(
            library: [LibraryRecord(LibraryEntry(item: item(id: 22, title: "Once")))],
            episodeProgress: [EpisodeProgressRecord(episodeProgress)],
            episodeHistory: [EpisodeHistoryRecord(episodeEvent)],
            movieHistory: [MovieHistoryRecord(movieEvent)],
            importedWorkRatings: [ImportedWorkRatingRecord(importedRating)],
            customLists: [], customListItems: [], premiereReminders: []
        )

        let first = try await WatchlistImportService.merge(backup, into: context)
        let second = try await WatchlistImportService.merge(backup, into: context)
        let saved = try context.fetch(FetchDescriptor<LibraryEntry>())
        let savedProgress = try context.fetch(FetchDescriptor<EpisodeProgress>())
        let savedEpisodeEvents = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())
        let savedMovieEvents = try context.fetch(FetchDescriptor<MovieWatchEvent>())
        let savedImportedRatings = try context.fetch(FetchDescriptor<ImportedWorkRating>())

        XCTAssertEqual(first.newLibraryItems, 1)
        XCTAssertEqual(first.newEpisodeStates, 1)
        XCTAssertEqual(first.newHistoryEvents, 1)
        XCTAssertEqual(first.newMovieHistoryEvents, 1)
        XCTAssertEqual(first.newImportedWorkRatings, 1)
        XCTAssertEqual(second.newLibraryItems, 0)
        XCTAssertEqual(second.newEpisodeStates, 0)
        XCTAssertEqual(second.newHistoryEvents, 0)
        XCTAssertEqual(second.newMovieHistoryEvents, 0)
        XCTAssertEqual(second.newImportedWorkRatings, 0)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(savedProgress.count, 1)
        XCTAssertEqual(savedProgress.first?.stableID, episodeProgress.stableID)
        XCTAssertEqual(savedEpisodeEvents.count, 1)
        XCTAssertEqual(savedEpisodeEvents.first?.id, episodeEvent.id)
        XCTAssertEqual(savedMovieEvents.count, 1)
        XCTAssertEqual(savedMovieEvents.first?.id, movieEvent.id)
        XCTAssertEqual(savedImportedRatings.count, 1)
        XCTAssertEqual(savedImportedRatings.first?.stableID, importedRating.stableID)
    }

    func testRecoveryImportReconcilesMatchingItemsAndPreservesLocalOnlyItems() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: LibraryEntry.self, EpisodeProgress.self,
            EpisodeWatchEvent.self, MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self, CustomListItem.self, PremiereReminder.self,
            configurations: configuration)
        let context = ModelContext(container)

        let existing = LibraryEntry(item: item(id: 1, title: "Current local title"))
        existing.personalNotes = "Local note"
        let localOnly = LibraryEntry(item: item(id: 2, title: "Device-only title"))
        context.insert(existing)
        context.insert(localOnly)
        try context.save()

        let backupEntry = LibraryEntry(item: item(id: 1, title: "Verified backup title"))
        backupEntry.personalNotes = "Verified backup note"
        let backup = WatchlistBackup(
            library: [LibraryRecord(backupEntry)],
            episodeProgress: [], episodeHistory: [], customLists: [],
            customListItems: [], premiereReminders: []
        )

        let summary = try await WatchlistImportService.merge(
            backup,
            into: context,
            replacingExistingLibraryRecords: true
        )
        let saved = try context.fetch(FetchDescriptor<LibraryEntry>())

        XCTAssertEqual(summary.newLibraryItems, 0)
        XCTAssertEqual(summary.matchingLibraryItems, 1)
        XCTAssertEqual(summary.localOnlyLibraryItems, 1)
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved.first(where: { $0.stableID == "movie-1" })?.title, "Verified backup title")
        XCTAssertEqual(saved.first(where: { $0.stableID == "movie-1" })?.personalNotes, "Verified backup note")
        XCTAssertNotNil(saved.first(where: { $0.stableID == "movie-2" }))
    }

    func testMergeRestoresEpisodeProgressHistoryListsAndReminders() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: LibraryEntry.self, EpisodeProgress.self,
            EpisodeWatchEvent.self, MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self, CustomListItem.self, PremiereReminder.self,
            configurations: configuration)
        let context = ModelContext(container)

        let episode = TVEpisode(
            id: 101,
            name: "Pilot",
            overview: "First episode",
            episodeNumber: 1,
            seasonNumber: 1,
            airDate: "2026-01-10",
            runtime: 45,
            stillPath: nil,
            voteAverage: 8
        )
        let progress = EpisodeProgress(seriesID: 1396, episode: episode, isWatched: true)
        let viewedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let event = EpisodeWatchEvent(
            id: UUID(),
            seriesID: 1396,
            episodeID: 101,
            seasonNumber: 1,
            episodeNumber: 1,
            episodeTitle: "Pilot",
            watchedAt: viewedAt,
            source: "manual"
        )
        let movieEvent = MovieWatchEvent(tmdbID: 550, title: "Fight Club", watchedAt: viewedAt)
        let importedRating = ImportedWorkRating(
            stableID: "episode|101|1396|1|1|1700000000|9.5|Pilot|Great episode|false",
            kind: "episode", tmdbID: 101, seriesID: 1396, seasonNumber: 1,
            episodeNumber: 1, title: "Pilot", score: 9.5,
            review: "Great episode", isSpoiler: false, createdAt: viewedAt
        )
        let list = CustomList(id: "list-favorites", name: "Favoriter",
            createdAt: viewedAt, updatedAt: viewedAt)
        let movie = item(id: 550, title: "Fight Club")
        let membership = CustomListItem(listID: list.id, item: movie)
        let reminder = PremiereReminder(
            stableID: "movie-550",
            tmdbID: 550,
            mediaKind: MediaKind.movie.rawValue,
            title: "Fight Club",
            premiereDate: Date(timeIntervalSince1970: 1_800_000_000),
            leadDays: 1,
            notificationID: "premiere-movie-550",
            dateCreated: viewedAt
        )
        let backup = WatchlistBackup(
            library: [],
            episodeProgress: [EpisodeProgressRecord(progress)],
            episodeHistory: [EpisodeHistoryRecord(event)],
            movieHistory: [MovieHistoryRecord(movieEvent)],
            importedWorkRatings: [ImportedWorkRatingRecord(importedRating)],
            customLists: [CustomListRecord(list)],
            customListItems: [CustomListItemRecord(membership)],
            premiereReminders: [PremiereReminderRecord(reminder)]
        )

        let summary = try await WatchlistImportService.merge(backup, into: context)

        XCTAssertEqual(summary.newEpisodeStates, 1)
        XCTAssertEqual(summary.newHistoryEvents, 1)
        XCTAssertEqual(summary.newMovieHistoryEvents, 1)
        XCTAssertEqual(summary.newImportedWorkRatings, 1)
        XCTAssertEqual(summary.newCustomLists, 1)
        XCTAssertEqual(summary.newCustomListItems, 1)
        XCTAssertEqual(summary.newReminders, 1)

        let restoredProgress = try context.fetch(FetchDescriptor<EpisodeProgress>())
        let restoredHistory = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())
        let restoredMovieHistory = try context.fetch(FetchDescriptor<MovieWatchEvent>())
        let restoredRatings = try context.fetch(FetchDescriptor<ImportedWorkRating>())
        let restoredLists = try context.fetch(FetchDescriptor<CustomList>())
        let restoredItems = try context.fetch(FetchDescriptor<CustomListItem>())
        let restoredReminders = try context.fetch(FetchDescriptor<PremiereReminder>())

        XCTAssertEqual(restoredProgress.first?.stableID, progress.stableID)
        XCTAssertTrue(restoredProgress.first?.isWatched == true)
        XCTAssertEqual(restoredHistory.first?.id, event.id)
        XCTAssertEqual(restoredHistory.first?.watchedAt, viewedAt)
        XCTAssertEqual(restoredMovieHistory.first?.tmdbID, 550)
        XCTAssertEqual(restoredMovieHistory.first?.watchedAt, viewedAt)
        XCTAssertEqual(restoredRatings.count, 1)
        XCTAssertEqual(restoredRatings.first?.stableID, importedRating.stableID)
        XCTAssertEqual(restoredRatings.first?.review, "Great episode")
        XCTAssertEqual(restoredRatings.first?.score, 9.5)
        XCTAssertEqual(restoredLists.first?.id, list.id)
        XCTAssertEqual(restoredItems.first?.stableID, membership.stableID)
        XCTAssertEqual(restoredReminders.first?.stableID, reminder.stableID)
        XCTAssertEqual(restoredReminders.first?.notificationID, reminder.notificationID)
    }

    func testRecoveryImportReconcilesAllMatchingRecordTypesAndPreservesLocalOnlyRecords() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: LibraryEntry.self, EpisodeProgress.self,
            EpisodeWatchEvent.self, MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self, CustomListItem.self, PremiereReminder.self,
            configurations: configuration)
        let context = ModelContext(container)

        let viewedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let restoredAt = Date(timeIntervalSince1970: 1_710_000_000)
        let episode = TVEpisode(
            id: 101, name: "Pilot", overview: "First episode",
            episodeNumber: 1, seasonNumber: 1, airDate: "2026-01-10",
            runtime: 45, stillPath: nil, voteAverage: 8
        )
        let backupProgress = EpisodeProgress(seriesID: 1396, episode: episode, isWatched: true)
        backupProgress.watchedAt = restoredAt
        backupProgress.dateUpdated = restoredAt
        let backupEpisodeEvent = EpisodeWatchEvent(
            id: UUID(), seriesID: 1396, episodeID: 101, seasonNumber: 1,
            episodeNumber: 1, episodeTitle: "Pilot (restored)",
            watchedAt: restoredAt, source: "backup"
        )
        let backupMovieEvent = MovieWatchEvent(
            id: UUID(), tmdbID: 550, title: "Fight Club (restored)",
            posterPath: nil, watchedAt: restoredAt, source: "backup"
        )
        let ratingID = "episode|101|1396|1|1|1700000000|9.5|Pilot|Great episode|false"
        let backupRating = ImportedWorkRating(
            stableID: ratingID, kind: "episode", tmdbID: 101, seriesID: 1396,
            seasonNumber: 1, episodeNumber: 1, title: "Pilot (restored)",
            score: 9.5, review: "Restored review", isSpoiler: true, createdAt: restoredAt
        )
        let backupList = CustomList(id: "list-recovery", name: "Restored list",
            createdAt: viewedAt, updatedAt: restoredAt)
        let backupMembership = CustomListItem(listID: backupList.id, item: item(id: 550, title: "Fight Club"))
        backupMembership.dateAdded = restoredAt
        let backupReminder = PremiereReminder(
            stableID: "movie-550", tmdbID: 550, mediaKind: MediaKind.movie.rawValue,
            title: "Fight Club (restored)", premiereDate: restoredAt,
            leadDays: 7, notificationID: "premiere-movie-550", dateCreated: restoredAt
        )

        let localProgress = EpisodeProgress(seriesID: 1396, episode: episode, isWatched: false)
        let localEpisodeEvent = EpisodeWatchEvent(
            id: backupEpisodeEvent.id, seriesID: 1396, episodeID: 101,
            seasonNumber: 1, episodeNumber: 1, episodeTitle: "Old episode",
            watchedAt: viewedAt, source: "old"
        )
        let localMovieEvent = MovieWatchEvent(
            id: backupMovieEvent.id, tmdbID: 550, title: "Old movie",
            posterPath: nil, watchedAt: viewedAt, source: "old"
        )
        let localRating = ImportedWorkRating(
            stableID: ratingID, kind: "episode", tmdbID: 101, seriesID: 1396,
            seasonNumber: 1, episodeNumber: 1, title: "Old rating",
            score: 2, review: "Old review", isSpoiler: false, createdAt: viewedAt
        )
        let localList = CustomList(id: backupList.id, name: "Old list",
            createdAt: viewedAt, updatedAt: viewedAt)
        let localMembership = CustomListItem(listID: backupList.id, item: item(id: 550, title: "Fight Club"))
        localMembership.dateAdded = viewedAt
        let localReminder = PremiereReminder(
            stableID: backupReminder.stableID, tmdbID: 550, mediaKind: MediaKind.movie.rawValue,
            title: "Old reminder", premiereDate: viewedAt, leadDays: 1,
            notificationID: "old-reminder", dateCreated: viewedAt
        )
        let localOnlyList = CustomList(id: "list-local-only", name: "Local only",
            createdAt: viewedAt, updatedAt: viewedAt)
        let localOnlyEpisode = TVEpisode(
            id: 202, name: "Local episode", overview: "Device-only episode",
            episodeNumber: 2, seasonNumber: 1, airDate: "2026-01-17",
            runtime: 45, stillPath: nil, voteAverage: 7
        )
        let localOnlyProgress = EpisodeProgress(
            seriesID: 999, episode: localOnlyEpisode, isWatched: true
        )
        let localOnlyEpisodeEvent = EpisodeWatchEvent(
            id: UUID(), seriesID: 999, episodeID: 202, seasonNumber: 1,
            episodeNumber: 2, episodeTitle: "Local episode",
            watchedAt: viewedAt, source: "manual"
        )
        let localOnlyMovieEvent = MovieWatchEvent(
            id: UUID(), tmdbID: 999, title: "Local-only movie",
            posterPath: nil, watchedAt: viewedAt, source: "manual"
        )
        let localOnlyRating = ImportedWorkRating(
            stableID: "movie|999|0|0|0|1700000000|8.0|Local-only movie|Local review|false",
            kind: "movie", tmdbID: 999, seriesID: nil, seasonNumber: nil,
            episodeNumber: nil, title: "Local-only movie", score: 8,
            review: "Local review", isSpoiler: false, createdAt: viewedAt
        )
        let localOnlyMembership = CustomListItem(
            listID: localOnlyList.id, item: item(id: 999, title: "Local-only list item")
        )
        let localOnlyReminder = PremiereReminder(
            stableID: "movie-999", tmdbID: 999, mediaKind: MediaKind.movie.rawValue,
            title: "Local-only reminder", premiereDate: viewedAt, leadDays: 1,
            notificationID: "premiere-movie-999", dateCreated: viewedAt
        )

        context.insert(localProgress)
        context.insert(localEpisodeEvent)
        context.insert(localMovieEvent)
        context.insert(localRating)
        context.insert(localList)
        context.insert(localMembership)
        context.insert(localReminder)
        context.insert(localOnlyList)
        context.insert(localOnlyProgress)
        context.insert(localOnlyEpisodeEvent)
        context.insert(localOnlyMovieEvent)
        context.insert(localOnlyRating)
        context.insert(localOnlyMembership)
        context.insert(localOnlyReminder)
        try context.save()

        let backup = WatchlistBackup(
            library: [],
            episodeProgress: [EpisodeProgressRecord(backupProgress)],
            episodeHistory: [EpisodeHistoryRecord(backupEpisodeEvent)],
            movieHistory: [MovieHistoryRecord(backupMovieEvent)],
            importedWorkRatings: [ImportedWorkRatingRecord(backupRating)],
            customLists: [CustomListRecord(backupList)],
            customListItems: [CustomListItemRecord(backupMembership)],
            premiereReminders: [PremiereReminderRecord(backupReminder)]
        )

        _ = try await WatchlistImportService.merge(
            backup, into: context, replacingExistingLibraryRecords: true
        )

        let progress = try context.fetch(FetchDescriptor<EpisodeProgress>())
        let episodeHistory = try context.fetch(FetchDescriptor<EpisodeWatchEvent>())
        let movieHistory = try context.fetch(FetchDescriptor<MovieWatchEvent>())
        let ratings = try context.fetch(FetchDescriptor<ImportedWorkRating>())
        let lists = try context.fetch(FetchDescriptor<CustomList>())
        let memberships = try context.fetch(FetchDescriptor<CustomListItem>())
        let reminders = try context.fetch(FetchDescriptor<PremiereReminder>())

        XCTAssertEqual(progress.count, 2)
        XCTAssertTrue(progress.first(where: { $0.stableID == backupProgress.stableID })?.isWatched == true)
        XCTAssertEqual(progress.first(where: { $0.stableID == backupProgress.stableID })?.watchedAt, restoredAt)
        XCTAssertTrue(progress.first(where: { $0.stableID == localOnlyProgress.stableID })?.isWatched == true)
        XCTAssertEqual(episodeHistory.count, 2)
        XCTAssertEqual(episodeHistory.first(where: { $0.id == backupEpisodeEvent.id })?.episodeTitle, "Pilot (restored)")
        XCTAssertEqual(episodeHistory.first(where: { $0.id == backupEpisodeEvent.id })?.sourceRawValue, "backup")
        XCTAssertNotNil(episodeHistory.first(where: { $0.id == localOnlyEpisodeEvent.id }))
        XCTAssertEqual(movieHistory.count, 2)
        XCTAssertEqual(movieHistory.first(where: { $0.id == backupMovieEvent.id })?.title, "Fight Club (restored)")
        XCTAssertEqual(movieHistory.first(where: { $0.id == backupMovieEvent.id })?.watchedAt, restoredAt)
        XCTAssertNotNil(movieHistory.first(where: { $0.id == localOnlyMovieEvent.id }))
        XCTAssertEqual(ratings.count, 2)
        XCTAssertEqual(ratings.first(where: { $0.stableID == backupRating.stableID })?.title, "Pilot (restored)")
        XCTAssertEqual(ratings.first(where: { $0.stableID == backupRating.stableID })?.review, "Restored review")
        XCTAssertEqual(ratings.first(where: { $0.stableID == backupRating.stableID })?.score, 9.5)
        XCTAssertTrue(ratings.first(where: { $0.stableID == backupRating.stableID })?.isSpoiler == true)
        XCTAssertNotNil(ratings.first(where: { $0.stableID == localOnlyRating.stableID }))
        XCTAssertEqual(lists.first(where: { $0.id == backupList.id })?.name, "Restored list")
        XCTAssertNotNil(lists.first(where: { $0.id == localOnlyList.id }))
        XCTAssertEqual(memberships.count, 2)
        XCTAssertEqual(memberships.first(where: { $0.stableID == backupMembership.stableID })?.dateAdded, restoredAt)
        XCTAssertNotNil(memberships.first(where: { $0.stableID == localOnlyMembership.stableID }))
        XCTAssertEqual(reminders.count, 2)
        XCTAssertEqual(reminders.first(where: { $0.stableID == backupReminder.stableID })?.title, "Fight Club (restored)")
        XCTAssertEqual(reminders.first(where: { $0.stableID == backupReminder.stableID })?.leadDays, 7)
        XCTAssertEqual(reminders.first(where: { $0.stableID == backupReminder.stableID })?.notificationID, "old-reminder")
        XCTAssertNotNil(reminders.first(where: { $0.stableID == localOnlyReminder.stableID }))
    }


    func testImportMatchesLegacyTelevisionIdentityWithoutCreatingDuplicate() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)
        let localItem = MediaItem(
            id: 1396, kind: .television, title: "Local Breaking Bad",
            overview: "Local overview", posterPath: nil, backdropPath: nil,
            releaseDate: nil, voteAverage: 9
        )
        let localEntry = LibraryEntry(item: localItem, status: .watching)
        localEntry.personalNotes = "Mina anteckningar"
        context.insert(localEntry)
        try context.save()

        let legacyEntry = LibraryEntry(
            item: MediaItem(
                id: 1396, kind: .television, title: "Backup Breaking Bad",
                overview: "Backup overview", posterPath: nil, backdropPath: nil,
                releaseDate: nil, voteAverage: 8
            )
        )
        legacyEntry.stableID = "tv-1396"
        legacyEntry.mediaKind = "tv"
        let backup = WatchlistBackup(
            library: [LibraryRecord(legacyEntry)],
            episodeProgress: [], episodeHistory: [], customLists: [],
            customListItems: [], premiereReminders: []
        )

        let preview = try await WatchlistImportService.preview(backup, in: context)
        let summary = try await WatchlistImportService.merge(backup, into: context)
        let saved = try context.fetch(FetchDescriptor<LibraryEntry>())

        XCTAssertEqual(preview.newLibraryItems, 0)
        XCTAssertEqual(preview.matchingLibraryItems, 1)
        XCTAssertEqual(summary.newLibraryItems, 0)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.title, "Local Breaking Bad")
        XCTAssertEqual(saved.first?.personalNotes, "Mina anteckningar")
        XCTAssertEqual(saved.first?.statusRawValue, LibraryStatus.watching.rawValue)
    }


    func testImportMatchesLegacyPremiereReminderWithoutCreatingDuplicate() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)
        let localReminder = PremiereReminder(
            stableID: "television-1396", tmdbID: 1396,
            mediaKind: MediaKind.television.rawValue, title: "Breaking Bad",
            premiereDate: Date(timeIntervalSince1970: 1_900_000_000),
            leadDays: 1, notificationID: "premiere-television-1396",
            dateCreated: Date(timeIntervalSince1970: 1_700_000_000)
        )
        context.insert(localReminder)
        try context.save()

        let legacyReminder = PremiereReminder(
            stableID: "tv-1396", tmdbID: 1396, mediaKind: "tv",
            title: "Backup Breaking Bad",
            premiereDate: Date(timeIntervalSince1970: 1_910_000_000),
            leadDays: 7, notificationID: "premiere-tv-1396",
            dateCreated: Date(timeIntervalSince1970: 1_710_000_000)
        )
        let backup = WatchlistBackup(
            library: [], episodeProgress: [], episodeHistory: [],
            customLists: [], customListItems: [],
            premiereReminders: [PremiereReminderRecord(legacyReminder)]
        )

        let preview = try await WatchlistImportService.preview(backup, in: context)
        let summary = try await WatchlistImportService.merge(backup, into: context)
        let saved = try context.fetch(FetchDescriptor<PremiereReminder>())

        XCTAssertEqual(preview.newReminders, 0)
        XCTAssertEqual(summary.newReminders, 0)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.stableID, "television-1396")
        XCTAssertEqual(saved.first?.notificationID, "premiere-television-1396")
    }

    func testRecoveryImportPreservesLocalPremiereNotificationIdentifier() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)
        let localReminder = PremiereReminder(
            stableID: "television-1396", tmdbID: 1396,
            mediaKind: MediaKind.television.rawValue, title: "Local title",
            premiereDate: Date(timeIntervalSince1970: 1_900_000_000),
            leadDays: 1, notificationID: "premiere-television-1396",
            dateCreated: Date(timeIntervalSince1970: 1_700_000_000)
        )
        context.insert(localReminder)
        try context.save()

        let legacyReminder = PremiereReminder(
            stableID: "tv-1396", tmdbID: 1396, mediaKind: "tv",
            title: "Restored title",
            premiereDate: Date(timeIntervalSince1970: 1_910_000_000),
            leadDays: 7, notificationID: "premiere-tv-1396",
            dateCreated: Date(timeIntervalSince1970: 1_710_000_000)
        )
        let backup = WatchlistBackup(
            library: [], episodeProgress: [], episodeHistory: [],
            customLists: [], customListItems: [],
            premiereReminders: [PremiereReminderRecord(legacyReminder)]
        )

        _ = try await WatchlistImportService.merge(
            backup, into: context, replacingExistingLibraryRecords: true
        )
        let saved = try context.fetch(FetchDescriptor<PremiereReminder>())

        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.stableID, "television-1396")
        XCTAssertEqual(saved.first?.title, "Restored title")
        XCTAssertEqual(saved.first?.leadDays, 7)
        XCTAssertEqual(saved.first?.notificationID, "premiere-television-1396")
    }



    func testLegacyReminderIdentityDoesNotScheduleDuplicateNotification() {
        let reminder = PremiereReminder(
            stableID: "tv-1396", tmdbID: 1396, mediaKind: "tv",
            title: "Breaking Bad",
            premiereDate: Date(timeIntervalSince1970: 1_910_000_000),
            leadDays: 7, notificationID: "premiere-tv-1396",
            dateCreated: Date(timeIntervalSince1970: 1_710_000_000)
        )
        let backup = WatchlistBackup(
            library: [], episodeProgress: [], episodeHistory: [],
            customLists: [], customListItems: [],
            premiereReminders: [PremiereReminderRecord(reminder)]
        )

        let reminderIDs = WatchlistImportService.reminderIDsToSchedule(
            from: backup,
            existingReminderIDs: ["television-1396"]
        )

        XCTAssertEqual(reminderIDs, Set(["tv-1396", "television-1396"]))
    }


    func testImportMatchesLegacyTelevisionCustomListMembershipWithoutDuplicate() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self,
            MovieWatchEvent.self, ImportedWorkRating.self, CustomList.self,
            CustomListItem.self, PremiereReminder.self,
            configurations: configuration
        )
        let context = ModelContext(container)
        let list = CustomList(id: "favorites", name: "Favoriter",
            createdAt: .now, updatedAt: .now)
        let localItem = MediaItem(
            id: 1396, kind: .television, title: "Local Breaking Bad",
            overview: "Local overview", posterPath: nil, backdropPath: nil,
            releaseDate: nil, voteAverage: 9
        )
        let localMembership = CustomListItem(listID: list.id, item: localItem)
        let localDateAdded = Date(timeIntervalSince1970: 1_700_000_000)
        localMembership.dateAdded = localDateAdded
        context.insert(list)
        context.insert(localMembership)
        try context.save()

        let legacyItem = MediaItem(
            id: 1396, kind: .television, title: "Backup Breaking Bad",
            overview: "Backup overview", posterPath: nil, backdropPath: nil,
            releaseDate: nil, voteAverage: 8
        )
        let legacyMembership = CustomListItem(listID: list.id, item: legacyItem)
        legacyMembership.stableID = "favorites::tv-1396"
        legacyMembership.mediaStableID = "tv-1396"
        legacyMembership.mediaKind = "tv"
        let backup = WatchlistBackup(
            library: [], episodeProgress: [], episodeHistory: [],
            customLists: [CustomListRecord(list)],
            customListItems: [CustomListItemRecord(legacyMembership)],
            premiereReminders: []
        )

        let preview = try await WatchlistImportService.preview(backup, in: context)
        let summary = try await WatchlistImportService.merge(backup, into: context)
        let saved = try context.fetch(FetchDescriptor<CustomListItem>())

        XCTAssertEqual(preview.newCustomListItems, 0)
        XCTAssertEqual(summary.newCustomListItems, 0)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.stableID, "favorites::television-1396")
        XCTAssertEqual(saved.first?.title, "Local Breaking Bad")
        XCTAssertEqual(saved.first?.dateAdded, localDateAdded)
    }

}
