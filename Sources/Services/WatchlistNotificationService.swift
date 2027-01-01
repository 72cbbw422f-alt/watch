import Foundation
import SwiftData
import UserNotifications

/// Local notification preferences and on-device scheduling for titles in the user's active watchlist.
/// Newly announced dates can only be discovered when the app refreshes its TMDB data.
enum WatchlistNotificationPreferences {
    static let masterKey = "watchlist.notifications.enabled"
    static let moviesKey = "watchlist.notifications.movies"
    static let episodesKey = "watchlist.notifications.episodes"
    static let seasonsKey = "watchlist.notifications.seasons"
    static let streamingKey = "watchlist.notifications.streaming"
    static let soundKey = "watchlist.notifications.sound"

    static var enabled: Bool { UserDefaults.standard.object(forKey: masterKey) as? Bool ?? true }
    static var movies: Bool { UserDefaults.standard.object(forKey: moviesKey) as? Bool ?? true }
    static var episodes: Bool { UserDefaults.standard.object(forKey: episodesKey) as? Bool ?? true }
    static var seasons: Bool { UserDefaults.standard.object(forKey: seasonsKey) as? Bool ?? true }
    static var streaming: Bool { UserDefaults.standard.object(forKey: streamingKey) as? Bool ?? false }
    static var sound: Bool { UserDefaults.standard.object(forKey: soundKey) as? Bool ?? true }
}

struct WatchlistNotificationSyncResult {
    let scheduled: Int
    let skipped: Int
}

private struct NotificationScheduleReplacementError: LocalizedError {
    let scheduling: Error
    let restoration: Error

    var errorDescription: String? {
        "The notification schedule could not be updated (\(scheduling.localizedDescription)) and the previous schedule could not be fully restored (\(restoration.localizedDescription))."
    }
}

/// Keeps notification metadata refreshes from repeating on every tab or
/// foreground transition while still allowing an explicit forced refresh.
/// Keeps app-managed requests below iOS's pending limit while preserving
/// capacity for the user's separately managed premiere reminders.
enum WatchlistNotificationCapacity {
    static let systemLimit = 64
    static let preferredManagedLimit = 60

    static func managedLimit(existingRequestCount: Int, existingManagedCount: Int) -> Int {
        let unmanagedCount = max(0, existingRequestCount - existingManagedCount)
        let availableSlots = max(0, systemLimit - unmanagedCount)
        return min(preferredManagedLimit, availableSlots)
    }
}

enum WatchlistImmediateNotificationPolicy {
    /// Returns candidate one-shot notification IDs that have already been
    /// delivered or recorded as sent, so a retry cannot enqueue them again.
    static func alreadySentIDs(candidateIDs: Set<String>, sentIDs: Set<String>) -> Set<String> {
        candidateIDs.intersection(sentIDs)
    }
}

enum WatchlistNotificationSyncPolicy {
    static let minimumInterval: TimeInterval = 6 * 60 * 60
    static let retryInterval: TimeInterval = 30 * 60

    static func shouldSynchronize(
        lastSync: Date?,
        now: Date = .now,
        force: Bool = false
    ) -> Bool {
        guard !force else { return true }
        guard let lastSync else { return true }
        return now.timeIntervalSince(lastSync) >= minimumInterval
    }

    static func completionTimestamp(
        now: Date = .now,
        hadTransientFailure: Bool
    ) -> Date {
        guard hadTransientFailure else { return now }
        return now.addingTimeInterval(-(minimumInterval - retryInterval))
    }
}

/// Parses TMDB's date-only values without accepting normalized or malformed dates.
enum WatchlistNotificationDateParser {
    static func parse(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let date = formatter.date(from: value),
              formatter.string(from: date) == value else { return nil }
        return date
    }
}

@MainActor
enum WatchlistNotificationService {
    private static var isSynchronizing = false
    private static var lastCompletedPreferenceSignature: String?
    private static let identifierPrefix = "watchlist-auto-"
    private static let lastSyncKey = "watchlist.notifications.lastLibrarySync"

    /// A waiting caller only needs another full pass when notification
    /// preferences changed while the active synchronization was running.
    private static var preferenceSignature: String {
        [
            WatchlistNotificationPreferences.enabled,
            WatchlistNotificationPreferences.movies,
            WatchlistNotificationPreferences.episodes,
            WatchlistNotificationPreferences.seasons,
            WatchlistNotificationPreferences.streaming,
            WatchlistNotificationPreferences.sound
        ].map { $0 ? "1" : "0" }.joined()
    }

    static func requestPermission() async throws -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        @unknown default:
            return false
        }
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Removes only the automatic premiere reminder for a movie the user has
    /// just marked as watched. Avoid a full-library TMDB synchronization for
    /// this single local status change.
    static func removeMoviePremiereNotification(tmdbID: Int) {
        let identifier = identifierPrefix + "movie-\(tmdbID)"
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    /// Rebuilds the app-managed local requests from current library metadata.
    /// This does not prompt for permission and never removes the user's manual premiere reminders.
    static func synchronize(
        in context: ModelContext,
        force: Bool = false
    ) async throws -> WatchlistNotificationSyncResult {
        let syncStart = ProcessInfo.processInfo.systemUptime
        let requestedPreferenceSignature = preferenceSignature
        let lastSyncAtRequest = UserDefaults.standard.object(forKey: lastSyncKey) as? Date
        WatchlistPerformanceLog.mark("notification_sync.begin force=\(force)")
        // Main-actor isolation does not prevent re-entry across async suspension.
        // Wait for the active pass, but coalesce callers when it has already
        // refreshed the same preference set. A changed setting still gets a pass.
        var waitedForActiveSync = false
        while isSynchronizing {
            waitedForActiveSync = true
            try Task.checkCancellation()
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        try Task.checkCancellation()
        if waitedForActiveSync,
           let completedAt = UserDefaults.standard.object(forKey: lastSyncKey) as? Date,
           completedAt != lastSyncAtRequest,
           preferenceSignature == requestedPreferenceSignature,
           lastCompletedPreferenceSignature == requestedPreferenceSignature {
            let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
            let managedCount = pending.filter { $0.identifier.hasPrefix(identifierPrefix) }.count
            WatchlistPerformanceLog.mark("notification_sync.coalesced waited=true")
            return WatchlistNotificationSyncResult(scheduled: managedCount, skipped: 0)
        }
        isSynchronizing = true
        defer { isSynchronizing = false }

        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let authorized = settings.authorizationStatus == .authorized ||
            settings.authorizationStatus == .provisional ||
            settings.authorizationStatus == .ephemeral

        let existing = await center.pendingNotificationRequests()
        let oldIDs = existing.map(\.identifier).filter { $0.hasPrefix(identifierPrefix) }

        guard WatchlistNotificationPreferences.enabled, authorized else {
            center.removePendingNotificationRequests(withIdentifiers: oldIDs)
            // When notifications are disabled or permission is unavailable,
            // the next activation must rebuild the full schedule immediately.
            // Keeping the previous timestamp would let the six-hour throttle
            // suppress that rebuild after the user re-enables notifications.
            UserDefaults.standard.removeObject(forKey: lastSyncKey)
            return WatchlistNotificationSyncResult(scheduled: 0, skipped: oldIDs.count)
        }

        let lastSync = UserDefaults.standard.object(forKey: lastSyncKey) as? Date
        guard WatchlistNotificationSyncPolicy.shouldSynchronize(lastSync: lastSync, force: force) else {
            return WatchlistNotificationSyncResult(scheduled: oldIDs.count, skipped: 0)
        }

        let descriptor = FetchDescriptor<LibraryEntry>(
            predicate: #Predicate {
                $0.statusRawValue == "monitoring" ||
                $0.statusRawValue == "watching" ||
                $0.statusRawValue == "watched"
            }
        )
        let returnWatchIDs = Set(
            (UserDefaults.standard.string(forKey: "watchlist.returnWatch.ids") ?? "")
                .split(separator: ",")
                .compactMap { Int($0) }
        )
        let entries = try context.fetch(descriptor).filter { entry in
            entry.statusRawValue != LibraryStatus.watched.rawValue ||
                ((entry.mediaKind == MediaKind.television.rawValue || entry.mediaKind == "tv") &&
                    returnWatchIDs.contains(entry.tmdbID))
        }
        let televisionEntryCount = entries.filter { $0.mediaKind != MediaKind.movie.rawValue }.count
        WatchlistPerformanceLog.mark("notification_sync.library_fetched entries=\(entries.count) television=\(televisionEntryCount)")
        // Fetch only watched history for TV titles in this sync. Keep the
        // batched-query benefit without loading unrelated or orphaned history
        // from the entire database into memory.
        let followedSeriesIDs = Array(Set(entries.compactMap { entry in
            entry.mediaKind == MediaKind.movie.rawValue ? nil : entry.tmdbID
        }))
        let watchedProgress = try context.fetch(
            FetchDescriptor<EpisodeProgress>(
                predicate: #Predicate {
                    $0.isWatched && followedSeriesIDs.contains($0.seriesID)
                }
            )
        )
        let watchEvents = try context.fetch(
            FetchDescriptor<EpisodeWatchEvent>(
                predicate: #Predicate {
                    followedSeriesIDs.contains($0.seriesID)
                }
            )
        )
        let watchedProgressBySeries = Dictionary(grouping: watchedProgress, by: \.seriesID)
        let watchEventsBySeries = Dictionary(grouping: watchEvents, by: \.seriesID)

        var requests: [UNNotificationRequest] = []
        var streamingSnapshotsToCommit: [String: (key: String, providerIDs: [Int])] = [:]
        var streamingBaselineSnapshotsToCommit: [String: [Int]] = [:]
        var seasonCountSnapshotsToCommit: [String: Int] = [:]
        var seasonCountNotificationSnapshots: [String: (key: String, count: Int)] = [:]
        // Resolve the Keychain-backed token once and reuse one client across the
        // whole library pass instead of rebuilding it for every title.
        let tmdbClient = TMDBConfiguration.isConfigured ? TMDBConfiguration.makeClient() : nil
        var hadTransientFailure = false
        var metadataSnapshots: [(entry: LibraryEntry, title: String?, code: String?, airDate: String?)] = []
        // Metadata is mutated while awaiting remote requests. If cancellation or
        // another error exits before the SwiftData save, restore every touched
        // entry so a later unrelated save cannot persist a partial refresh.
        var didCommitMetadata = false
        defer {
            if !didCommitMetadata {
                for snapshot in metadataSnapshots {
                    snapshot.entry.nextEpisodeTitle = snapshot.title
                    snapshot.entry.nextEpisodeCode = snapshot.code
                    snapshot.entry.nextEpisodeAirDate = snapshot.airDate
                }
            }
        }

        var televisionDetailsCount = 0
        var televisionDetailsDuration: TimeInterval = 0
        var streamingLookupCount = 0
        var streamingLookupDuration: TimeInterval = 0
        // Process remote notification metadata in small batches. Each pause
        // gives interactive screens priority instead of starting another
        // uninterrupted run of provider and TV-detail requests.
        for (entryIndex, entry) in entries.enumerated() {
            if entryIndex > 0 && entryIndex.isMultiple(of: 4) {
                try Task.checkCancellation()
                WatchlistPerformanceLog.mark("notification_sync.batch_yield completed=\(entryIndex) total=\(entries.count)")
                try await Task.sleep(nanoseconds: 300_000_000)
            }

            if WatchlistNotificationPreferences.streaming, let tmdbClient {
                let streamingStart = ProcessInfo.processInfo.systemUptime
                do {
                    if let availability = try await tmdbClient.watchProviders(for: entry.mediaItem, country: "SE") {
                        let streamingElapsed = ProcessInfo.processInfo.systemUptime - streamingStart
                        streamingLookupCount += 1
                        streamingLookupDuration += streamingElapsed
                        WatchlistPerformanceLog.measure("notification_sync.streaming_lookup id=\(entry.tmdbID)", since: streamingStart)
                        let currentProviderIDs = Set((availability.flatrate ?? []).map(\.providerID))
                        let snapshotKey = "watchlist.notifications.streamingProviders.\(entry.stableID)"
                        let hasPreviousSnapshot = UserDefaults.standard.object(forKey: snapshotKey) != nil
                        let previousProviderIDs = Set(UserDefaults.standard.array(forKey: snapshotKey) as? [Int] ?? [])
                        if hasPreviousSnapshot {
                            let newlyAvailable = currentProviderIDs.subtracting(previousProviderIDs)
                            if !newlyAvailable.isEmpty {
                                let names = (availability.flatrate ?? [])
                                    .filter { newlyAvailable.contains($0.providerID) }
                                    .sorted { $0.displayPriority < $1.displayPriority }
                                    .map(\.providerName)
                                let serviceText = names.isEmpty ? "a streaming service" : names.joined(separator: ", ")
                                let notificationID = "streaming-\(entry.stableID)-\(newlyAvailable.sorted().map { String($0) }.joined(separator: "-"))"
                                let request = makeImmediateRequest(
                                    id: notificationID,
                                    title: "Now Streaming",
                                    body: "\(entry.title) is now available on \(serviceText)."
                                )
                                requests.append(request)
                                streamingSnapshotsToCommit[request.identifier] = (
                                    key: snapshotKey,
                                    providerIDs: currentProviderIDs.sorted()
                                )
                            } else {
                                // Stage the refreshed baseline until notification scheduling and
                                // the SwiftData save both complete successfully.
                                streamingBaselineSnapshotsToCommit[snapshotKey] = currentProviderIDs.sorted()
                            }
                        } else {
                            // First successful lookup establishes a baseline without sending a false alert.
                            streamingBaselineSnapshotsToCommit[snapshotKey] = currentProviderIDs.sorted()
                        }
                    } else {
                        streamingLookupCount += 1
                        streamingLookupDuration += ProcessInfo.processInfo.systemUptime - streamingStart
                        // No country result is unknown, not proof that the title
                        // has no subscription providers. Preserve the last known
                        // snapshot so a temporary catalogue gap cannot create a
                        // false "newly available" notification later.
                        hadTransientFailure = true
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    streamingLookupCount += 1
                    streamingLookupDuration += ProcessInfo.processInfo.systemUptime - streamingStart
                    WatchlistPerformanceLog.measure("notification_sync.streaming_lookup_failed id=\(entry.tmdbID)", since: streamingStart)
                    hadTransientFailure = true
                    // Provider availability is optional; retry after a shorter backoff.
                }
            }

            if entry.mediaKind == MediaKind.movie.rawValue {
                guard WatchlistNotificationPreferences.movies,
                      let rawDate = entry.releaseDate,
                      let releaseDate = WatchlistNotificationDateParser.parse(rawDate),
                      let request = makeRequest(
                        id: "movie-\(entry.tmdbID)",
                        title: "Premieres Today",
                        body: "\(entry.title) premieres today.",
                        date: releaseDate
                      ) else { continue }
                requests.append(request)
            } else {
                // Only fetch TV metadata when a corresponding notification type
                // is enabled. Otherwise a library sync should not spend network
                // time refreshing data that cannot produce a notification.
                let needsEpisodeMetadata = WatchlistNotificationPreferences.episodes
                let needsSeasonMetadata = WatchlistNotificationPreferences.seasons
                var upcomingSeason: TVSeason?
                if (needsEpisodeMetadata || needsSeasonMetadata), let tmdbClient {
                    do {
                        let detailsStart = ProcessInfo.processInfo.systemUptime
                        let details = try await tmdbClient.televisionDetails(id: entry.tmdbID)
                        let detailsElapsed = ProcessInfo.processInfo.systemUptime - detailsStart
                        televisionDetailsCount += 1
                        televisionDetailsDuration += detailsElapsed
                        WatchlistPerformanceLog.measure("notification_sync.tv_details id=\(entry.tmdbID)", since: detailsStart)
                        let knownSeasonKey = "watchlist.notifications.knownSeasonCount.\(entry.tmdbID)"
                        let currentSeasonCount = details.regularSeasons.count
                        if let knownCount = UserDefaults.standard.object(forKey: knownSeasonKey) as? Int,
                           currentSeasonCount > knownCount,
                           WatchlistNotificationPreferences.seasons {
                            let request = makeImmediateRequest(
                                id: "season-announced-\(entry.tmdbID)-\(currentSeasonCount)",
                                title: "New Season Confirmed",
                                body: "\(entry.title) has a new season."
                            )
                            requests.append(request)
                            seasonCountNotificationSnapshots[request.identifier] = (
                                key: knownSeasonKey,
                                count: currentSeasonCount
                            )
                        } else {
                            // Commit the baseline only after the synchronization succeeds.
                            seasonCountSnapshotsToCommit[knownSeasonKey] = currentSeasonCount
                        }
                        metadataSnapshots.append((
                            entry: entry,
                            title: entry.nextEpisodeTitle,
                            code: entry.nextEpisodeCode,
                            airDate: entry.nextEpisodeAirDate
                        ))
                        if let next = details.nextEpisodeToAir {
                            entry.nextEpisodeTitle = next.name
                            entry.nextEpisodeCode = next.displayCode
                            entry.nextEpisodeAirDate = next.airDate
                        } else {
                            entry.nextEpisodeTitle = nil
                            entry.nextEpisodeCode = nil
                            entry.nextEpisodeAirDate = nil
                        }
                        let watchedEpisodes = watchedProgressBySeries[entry.tmdbID] ?? []
                        let watchHistory = watchEventsBySeries[entry.tmdbID] ?? []
                        let latestWatchedSeason = UpcomingSeriesSelection.highestWatchedSeason(
                            progressSeasonNumbers: watchedEpisodes.map(\.seasonNumber),
                            historySeasonNumbers: watchHistory.map(\.seasonNumber)
                        )
                        let currentlyScheduledSeason = seasonNumber(from: entry.nextEpisodeCode ?? "")
                        let latestRelevantSeason = max(latestWatchedSeason, currentlyScheduledSeason)
                        upcomingSeason = details.regularSeasons
                            .filter { $0.seasonNumber > latestRelevantSeason }
                            .filter { season in
                                guard let date = season.airDate,
                                      let parsed = WatchlistNotificationDateParser.parse(date) else { return false }
                                return Calendar.current.startOfDay(for: parsed) >= Calendar.current.startOfDay(for: .now)
                            }
                            .sorted { $0.seasonNumber < $1.seasonNumber }
                            .first
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        hadTransientFailure = true
                        // Keep the last known metadata; a later foreground sync can retry.
                    }
                }

                if WatchlistNotificationPreferences.seasons,
                   let season = upcomingSeason,
                   let seasonDate = season.airDate.flatMap({ WatchlistNotificationDateParser.parse($0) }) {
                    if let request = makeRequest(
                        id: "season-\(entry.tmdbID)-\(season.seasonNumber)",
                        title: "New Season",
                        body: "\(season.displayName) of \(entry.title) premieres today.",
                        date: seasonDate
                    ) { requests.append(request) }
                } else if let rawDate = entry.nextEpisodeAirDate,
                          let airDate = WatchlistNotificationDateParser.parse(rawDate) {
                    let code = entry.nextEpisodeCode ?? ""
                    let seasonNumberValue = seasonNumber(from: code)
                    let episodeNumberValue = episodeNumber(from: code)
                    let isSeasonPremiere = seasonNumberValue > 1 && episodeNumberValue == 1

                    if isSeasonPremiere && WatchlistNotificationPreferences.seasons {
                        if let request = makeRequest(
                            id: "season-\(entry.tmdbID)-\(seasonNumberValue)",
                            title: "New Season",
                            body: "Season \(seasonNumberValue) of \(entry.title) premieres today.",
                            date: airDate
                        ) { requests.append(request) }
                    } else if entry.statusRawValue == LibraryStatus.watching.rawValue,
                              WatchlistNotificationPreferences.episodes,
                              let request = makeRequest(
                                id: "episode-\(entry.tmdbID)-\(code)",
                                title: "Nytt avsnitt",
                                body: entry.nextEpisodeTitle.map { "\(entry.title): \($0) premieres today." }
                                    ?? "\(entry.title) has a new episode today.",
                                date: airDate
                              ) {
                        requests.append(request)
                    }
                }
            }
        }

        // One-shot alerts must not be re-created after delivery. A transient
        // metadata failure can trigger a 30-minute retry, so pending requests
        // alone are insufficient once iOS has already delivered an alert.
        let deliveredIDs = Set(
            (await center.deliveredNotifications()).map { $0.request.identifier }
        )
        let sentImmediateKey = "watchlist.notifications.sentImmediateIDs"
        var sentImmediateIDs = Set(
            UserDefaults.standard.stringArray(forKey: sentImmediateKey) ?? []
        )
        sentImmediateIDs.formUnion(deliveredIDs)
        let immediateCandidateIDs = Set(
            requests.filter { $0.trigger is UNTimeIntervalNotificationTrigger }
                .map(\.identifier)
        )
        let alreadySentIDs = WatchlistImmediateNotificationPolicy.alreadySentIDs(
            candidateIDs: immediateCandidateIDs,
            sentIDs: sentImmediateIDs
        )
        let filteredRequests = requests.filter {
            !($0.trigger is UNTimeIntervalNotificationTrigger &&
              sentImmediateIDs.contains($0.identifier))
        }
        if !alreadySentIDs.isEmpty {
            WatchlistPerformanceLog.mark("notification_sync.duplicate_immediate_suppressed count=\(alreadySentIDs.count)")
        }

        // Keep the nearest known events within the remaining iOS capacity.
        // Manual premiere reminders are not ours to remove, so reserve their
        // existing slots before replacing the app-managed schedule.
        let orderedRequests: [UNNotificationRequest] = filteredRequests.sorted {
            (lhs: UNNotificationRequest, rhs: UNNotificationRequest) -> Bool in
            scheduledDate(for: lhs.trigger) < scheduledDate(for: rhs.trigger)
        }
        let managedLimit = WatchlistNotificationCapacity.managedLimit(
            existingRequestCount: existing.count,
            existingManagedCount: oldIDs.count
        )
        let limitedRequests: [UNNotificationRequest] = Array(orderedRequests.prefix(managedLimit))

        // A cancelled refresh must not persist a partial metadata snapshot or
        // replace the previous notification schedule.
        try Task.checkCancellation()

        // Persist refreshed library metadata before touching the notification
        // center. If the save fails, restore only the fields this sync changed;
        // pending requests from earlier successful syncs remain untouched.
        // Snapshot values are captured from the pre-sync state below via the
        // original values retained for each entry.
        WatchlistPerformanceLog.mark("notification_sync.remote_work_complete tvDetails=\(televisionDetailsCount) tvDurationSeconds=\(String(format: "%.3f", televisionDetailsDuration)) streamingLookups=\(streamingLookupCount) streamingDurationSeconds=\(String(format: "%.3f", streamingLookupDuration)) requests=\(limitedRequests.count)")
        try context.save()
        didCommitMetadata = true

        // Remove obsolete app-managed requests before adding the replacement set.
        // Adding first can temporarily exceed iOS's pending-notification limit
        // when the previous schedule is already full (60 requests).
        let retainedIDs = Set(limitedRequests.map(\.identifier))
        let obsoleteIDs = oldIDs.filter { !retainedIDs.contains($0) }
        // If the scene was deactivated after the metadata save, keep the old
        // notification schedule intact rather than starting a replacement.
        try Task.checkCancellation()
        center.removePendingNotificationRequests(withIdentifiers: obsoleteIDs)

        // Replace the app-managed schedule as a recoverable operation. Keep
        // the original requests in memory so a partial add failure cannot leave
        // the user with a silently truncated schedule. Check cancellation
        // between additions so the catch path can restore the previous set.
        do {
            for request in limitedRequests {
                try Task.checkCancellation()
                try await center.add(request)
            }
        } catch {
            let schedulingError = error
            let currentRequests = await center.pendingNotificationRequests()
            let currentManagedIDs = currentRequests.map(\.identifier)
                .filter { $0.hasPrefix(identifierPrefix) }
            center.removePendingNotificationRequests(withIdentifiers: currentManagedIDs)

            var restorationError: Error?
            for request in existing where request.identifier.hasPrefix(identifierPrefix) {
                do {
                    try await center.add(request)
                } catch {
                    // Continue restoring the remaining requests. One rejected
                    // request must not prevent unrelated reminders returning.
                    if restorationError == nil {
                        restorationError = error
                    }
                }
            }

            if let restorationError {
                throw NotificationScheduleReplacementError(
                    scheduling: schedulingError,
                    restoration: restorationError
                )
            }
            throw schedulingError
        }

        sentImmediateIDs.formUnion(
            limitedRequests
                .filter { $0.trigger is UNTimeIntervalNotificationTrigger }
                .map(\.identifier)
        )
        // Bound the persisted de-duplication history while retaining recent IDs.
        let recentSentIDs = Array(sentImmediateIDs).sorted().suffix(500)
        UserDefaults.standard.set(Array(recentSentIDs), forKey: sentImmediateKey)
        for (key, providerIDs) in streamingBaselineSnapshotsToCommit {
            UserDefaults.standard.set(providerIDs, forKey: key)
        }
        for requestID in retainedIDs {
            if let snapshot = streamingSnapshotsToCommit[requestID] {
                UserDefaults.standard.set(snapshot.providerIDs, forKey: snapshot.key)
            }
            if let snapshot = seasonCountNotificationSnapshots[requestID] {
                UserDefaults.standard.set(snapshot.count, forKey: snapshot.key)
            }
        }
        for (key, count) in seasonCountSnapshotsToCommit {
            UserDefaults.standard.set(count, forKey: key)
        }
        UserDefaults.standard.set(
            WatchlistNotificationSyncPolicy.completionTimestamp(hadTransientFailure: hadTransientFailure),
            forKey: lastSyncKey
        )
        lastCompletedPreferenceSignature = preferenceSignature
        WatchlistPerformanceLog.measure("notification_sync.complete scheduled=\(limitedRequests.count) failedTransient=\(hadTransientFailure)", since: syncStart)
        return WatchlistNotificationSyncResult(
            scheduled: limitedRequests.count,
            skipped: max(0, requests.count - limitedRequests.count)
        )
    }

    private static func scheduledDate(for trigger: UNNotificationTrigger?) -> Date {
        if let calendarTrigger = trigger as? UNCalendarNotificationTrigger {
            return calendarTrigger.nextTriggerDate() ?? .distantFuture
        }
        if let intervalTrigger = trigger as? UNTimeIntervalNotificationTrigger {
            return intervalTrigger.nextTriggerDate() ?? .distantFuture
        }
        return .distantFuture
    }

    private static func makeImmediateRequest(id: String, title: String, body: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = WatchlistNotificationPreferences.sound ? .default : nil
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        return UNNotificationRequest(identifier: identifierPrefix + id, content: content, trigger: trigger)
    }

    private static func makeRequest(id: String, title: String, body: String, date: Date) -> UNNotificationRequest? {
        let calendar = Calendar.current
        guard calendar.startOfDay(for: date) >= calendar.startOfDay(for: .now) else { return nil }
        if calendar.isDateInToday(date) {
            return makeImmediateRequest(id: id, title: title, body: body)
        }
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        guard calendar.date(from: components) != nil else { return nil }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = WatchlistNotificationPreferences.sound ? .default : nil
        // Date-only trigger: deliver at the start of the local calendar day, not at a user-selected digest time.
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: identifierPrefix + id, content: content, trigger: trigger)
    }

    private static func seasonNumber(from code: String) -> Int {
        guard let range = code.range(of: #"S(\d{2})"#, options: .regularExpression),
              let value = Int(code[range].dropFirst()) else { return 0 }
        return value
    }

    private static func episodeNumber(from code: String) -> Int {
        guard let range = code.range(of: #"E(\d{2})"#, options: .regularExpression),
              let value = Int(code[range].dropFirst()) else { return 0 }
        return value
    }
}
