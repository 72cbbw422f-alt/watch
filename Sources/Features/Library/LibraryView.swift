import SwiftUI
import SwiftData
import NukeUI
import Nuke

enum LibraryEpisodeProgressCounts {
    static func make(
        events: [EpisodeWatchEvent],
        progress: [EpisodeProgress]
    ) -> [Int: Int] {
        // Progress rows may contain duplicate stable IDs after imports or
        // recovery. A Set gives the same lookup semantics without trapping on
        // duplicate keys while preserving the event/progress de-duplication.
        let progressIDs = Set(progress.map(\.stableID))
        var seenEpisodes = Set<String>()
        var counts: [Int: Int] = [:]

        for event in events where !progressIDs.contains(event.episodeStableID) {
            if seenEpisodes.insert(event.episodeStableID).inserted {
                counts[event.seriesID, default: 0] += 1
            }
        }
        for entry in progress where entry.isWatched {
            if seenEpisodes.insert(entry.stableID).inserted {
                counts[entry.seriesID, default: 0] += 1
            }
        }
        return counts
    }
}

private enum LibrarySortOrder: Equatable {
    case recentlyAdded
    case title
    case highestRated
}

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \LibraryEntry.dateUpdated, order: .reverse) private var entries: [LibraryEntry]
    @Query(sort: \EpisodeProgress.dateUpdated, order: .reverse) private var episodeProgress: [EpisodeProgress]
    // The library only needs distinct episode identities per series; sorting the entire
    // immutable history by timestamp adds persistent-store work without changing counts.
    @Query private var episodeWatchEvents: [EpisodeWatchEvent]
    @State private var selectedStatus: LibraryStatus?
    @State private var favoritesOnly = false
    @State private var searchText = ""
    @State private var appliedSearchText = ""
    @State private var sortOrder = LibrarySortOrder.recentlyAdded
    @State private var usesPosterGrid = true
    @State private var selectedKind: LibraryKindFilter = .all
    @State private var displayedLimit = 90
    @State private var hasAttemptedArtworkRepair = false
    @AppStorage("watchlist.artworkRepairDeferredStableIDs") private var deferredArtworkRepairIDs = ""
    @State private var isRepairingArtwork = false
    @State private var artworkRepairMessage: String?
    @State private var watchedEpisodeCountsBySeries: [Int: Int] = [:]

    private struct LibrarySnapshot {
        var visibleEntries: [LibraryEntry] = []
        var watched = 0
        var watching = 0
        var favorites = 0
    }

    @State private var librarySnapshot = LibrarySnapshot()

    private var librarySnapshotSeedKey: String {
        let latestUpdate = entries.first?.dateUpdated.timeIntervalSince1970 ?? 0
        return "\(entries.count)#\(latestUpdate)#\(selectedStatus?.rawValue ?? "all")#\(selectedKind)#\(favoritesOnly)#\(sortOrder)#\(appliedSearchText)"
    }

    private func makeLibrarySnapshot() -> LibrarySnapshot {
        let term = appliedSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var matching: [LibraryEntry] = []
        var watchedCount = 0
        var watchingCount = 0
        var favoriteCount = 0

        // Collect the screen's filtered rows and summary counters in one pass.
        for entry in entries {
            if entry.status == .watched { watchedCount += 1 }
            if entry.status == .watching { watchingCount += 1 }
            if entry.isFavorite { favoriteCount += 1 }

            let matches = (selectedStatus == nil || entry.status == selectedStatus)
                && (selectedKind == .all || (selectedKind == .movies ? entry.mediaKind == "movie" : MediaKind.isTelevisionStorageValue(entry.mediaKind)))
                && (!favoritesOnly || entry.isFavorite)
                && (term.isEmpty ||
                    entry.title.localizedCaseInsensitiveContains(term) ||
                    entry.personalNotes.localizedCaseInsensitiveContains(term))
            if matches { matching.append(entry) }
        }

        switch sortOrder {
        case .recentlyAdded:
            matching.sort { $0.dateAdded > $1.dateAdded }
        case .title:
            matching.sort {
                let comparison = $0.title.localizedCaseInsensitiveCompare($1.title)
                if comparison != .orderedSame { return comparison == .orderedAscending }
                return $0.dateAdded > $1.dateAdded
            }
        case .highestRated:
            matching.sort {
                switch ($0.personalRating, $1.personalRating) {
                case let (first?, second?) where first != second:
                    return first > second
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                }
            }
        }

        return LibrarySnapshot(visibleEntries: matching, watched: watchedCount, watching: watchingCount, favorites: favoriteCount)
    }

    private func watchedEpisodeCount(for entry: LibraryEntry) -> Int {
        guard MediaKind.isTelevisionStorageValue(entry.mediaKind) else { return 0 }
        return watchedEpisodeCountsBySeries[entry.tmdbID, default: 0]
    }

    private var watchedEpisodeIdentity: String {
        // Progress is sorted newest-updated first. Every watched-state mutation
        // updates dateUpdated, so count + newest timestamp invalidates the
        // derived counts without hashing thousands of rows during every render.
        let latestProgressUpdate = episodeProgress.first?.dateUpdated.timeIntervalSince1970 ?? 0
        return "\(episodeWatchEvents.count)-\(episodeProgress.count)-\(latestProgressUpdate)"
    }

    var body: some View {
        let snapshot = librarySnapshot
        let visibleEntries = snapshot.visibleEntries
        let displayedEntries = Array(visibleEntries.prefix(displayedLimit))
        let watchedCounts = watchedEpisodeCountsBySeries
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                // Keep off-screen library sections deferred as the user scrolls.
                LazyVStack(alignment: .leading, spacing: 25) {
                    header
                    searchAndSort
                    NavigationLink {
                        CustomListsView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "rectangle.stack")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(WatchlistColor.accent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Mina listor")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(WatchlistColor.primaryText)
                                Text("Skapa egna samlingar av filmer och serier")
                                    .font(.system(size: 10))
                                    .foregroundStyle(WatchlistColor.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(WatchlistColor.mutedText)
                        }
                        .padding(14)
                        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 13))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 18)
                    collectionStats(watched: snapshot.watched, watching: snapshot.watching, favorites: snapshot.favorites)
                    mediaKindFilters(resultCount: visibleEntries.count)
                    statusFilters
                    if visibleEntries.isEmpty {
                        if entries.isEmpty {
                            emptyState
                        } else {
                            noResultsState
                        }
                    } else if usesPosterGrid {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 176), spacing: 12)], alignment: .leading, spacing: 18) {
                            ForEach(displayedEntries) { entry in
                                NavigationLink(value: entry.mediaItem) {
                                    LibraryPosterTile(entry: entry, watchedEpisodeCount: watchedCounts[entry.tmdbID, default: 0])
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 18)
                    } else {
                        LazyVStack(spacing: 11) {
                            ForEach(displayedEntries) { entry in
                                NavigationLink(value: entry.mediaItem) {
                                    LibraryRow(entry: entry, watchedEpisodeCount: watchedCounts[entry.tmdbID, default: 0])
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 18)
                    }

                    if displayedEntries.count < visibleEntries.count {
                        Button {
                            displayedLimit = min(displayedLimit + 90, visibleEntries.count)
                        } label: {
                            HStack(spacing: 8) {
                                Text("Show more")
                                Text("·")
                                Text("\(visibleEntries.count - displayedEntries.count) kvar")
                                    .foregroundStyle(WatchlistColor.mutedText)
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WatchlistColor.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 18)
                    }
                }
                .padding(.top, 22)
                .padding(.bottom, 42)
            }
        }
        .onAppear {
            WatchlistPerformanceLog.mark("library.first_appear entries=\(entries.count) progress=\(episodeProgress.count) events=\(episodeWatchEvents.count)")
        }
        .task(id: librarySnapshotSeedKey) {
            let snapshotStart = ProcessInfo.processInfo.systemUptime
            // Filtering and sorting a large imported library belongs in an
            // invalidation task, not in body where image and scroll updates
            // would repeat the full collection scan.
            await Task.yield()
            guard !Task.isCancelled else { return }
            librarySnapshot = makeLibrarySnapshot()
            WatchlistPerformanceLog.measure("library.snapshot_built total=\(entries.count)", since: snapshotStart)
        }
        .task(id: searchText) {
            // Avoid rescanning the entire SwiftData collection for every
            // keystroke. Apply the search after a short pause in typing.
            do {
                try await Task.sleep(for: .milliseconds(250))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            appliedSearchText = searchText
            displayedLimit = 90
        }
        .onChange(of: selectedStatus) { _, _ in displayedLimit = 90 }
        .onChange(of: favoritesOnly) { _, _ in displayedLimit = 90 }
        .onChange(of: selectedKind) { _, _ in displayedLimit = 90 }
        .onChange(of: sortOrder) { _, _ in displayedLimit = 90 }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: MediaItem.self) { item in
            MediaDetailView(item: item)
        }
        .task(id: watchedEpisodeIdentity) {
            let start = ProcessInfo.processInfo.systemUptime
            rebuildWatchedEpisodeCounts()
            WatchlistPerformanceLog.measure("library.watched_episode_counts_built", since: start)
        }
        .task {
            // Let the first visible poster requests start before background
            // metadata repair competes for the same network and decode budget.
            do {
                try await Task.sleep(for: .seconds(1.5))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await hydrateMissingArtworkIfNeeded()
        }
        .onDisappear {
            // A LibraryView can stay alive inside a tab/navigation container.
            // Reset the per-visit guard so the next genuine visit can repair
            // the next bounded batch instead of silently stopping after 24.
            hasAttemptedArtworkRepair = false
        }
        .alert("Omslag kunde inte hämtas", isPresented: Binding(
            get: { artworkRepairMessage != nil },
            set: { if !$0 { artworkRepairMessage = nil } }
        )) {
            Button("OK", role: .cancel) { artworkRepairMessage = nil }
        } message: {
            Text(artworkRepairMessage ?? "An unexpected error occurred.")
        }
    }

    private func rebuildWatchedEpisodeCounts() {
        // The event log can be large after a Seenr import. Rebuild the lookup
        // only when the number of source records changes, not on every SwiftUI
        // body evaluation caused by scrolling, image loading or selection.
        // Measure the work before considering moving it off the main actor or
        // changing the persistence query shape.
        let start = ProcessInfo.processInfo.systemUptime
        let counts = LibraryEpisodeProgressCounts.make(
            events: episodeWatchEvents,
            progress: episodeProgress
        )
        watchedEpisodeCountsBySeries = counts
        WatchlistPerformanceLog.measure(
            "library.episode_counts_built events=\(episodeWatchEvents.count) progress=\(episodeProgress.count) series=\(counts.count)",
            since: start
        )
    }

    @MainActor
    private func hydrateMissingArtworkIfNeeded() async {
        guard !hasAttemptedArtworkRepair, TMDBConfiguration.isConfigured else { return }
        guard entries.contains(where: { entry in
            entry.mediaItem.posterURL == nil
                || (entry.backdropPath != nil && entry.mediaItem.backdropURL == nil)
        }) else {
            hasAttemptedArtworkRepair = true
            return
        }

        isRepairingArtwork = true
        defer { isRepairingArtwork = false }
        do {
            // Repair only a small batch during library entry. A full-catalog
            // TMDB sweep here can delay first use and compete with poster loading.
            let deferredIDs = Set(deferredArtworkRepairIDs.split(separator: "\n").map(String.init))
            let result = try await SeenrImportService.hydrateMissingMetadata(
                in: modelContext,
                maximumEntries: 24,
                excludingStableIDs: deferredIDs
            ) { _, _, _ in }

            if result.total == 0 {
                // Every remaining missing poster has already failed in this
                // repair cycle. Clear the cooldown so the next library visit
                // can retry them instead of permanently skipping them.
                deferredArtworkRepairIDs = ""
            } else if !result.deferredStableIDs.isEmpty {
                let updatedDeferredIDs = deferredIDs.union(result.deferredStableIDs)
                deferredArtworkRepairIDs = updatedDeferredIDs.sorted().joined(separator: "\n")
            }
            // One bounded batch per library visit. Failed titles are deferred
            // while later missing titles get their turn on subsequent visits.
            hasAttemptedArtworkRepair = true
        } catch {
            // Leaving the library or replacing this task can cancel an in-flight
            // metadata repair. Cancellation is expected control flow, not an
            // artwork/network failure, and must never surface an alert.
            if Task.isCancelled || error is CancellationError {
                return
            }
            artworkRepairMessage = error.localizedDescription
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 7) {
                Text("DIN SAMLING")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(2)
                    .foregroundStyle(WatchlistColor.accent)
                Text("Mitt bibliotek")
                    .font(.system(size: 31, weight: .bold, design: .serif))
                    .tracking(-0.8)
                    .foregroundStyle(WatchlistColor.primaryText)
                Text("\(entries.count) titlar i din samling")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(WatchlistColor.secondaryText)
            }

            Spacer(minLength: 0)

            ZStack {
                Circle()
                    .fill(WatchlistColor.accent.opacity(0.10))
                Circle()
                    .stroke(WatchlistColor.accent.opacity(0.28), lineWidth: 1)
                Image(systemName: "books.vertical.fill")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(WatchlistColor.accent)
            }
            .frame(width: 54, height: 54)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 20)
    }

    private var searchAndSort: some View {
        HStack(spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(WatchlistColor.accent)
                TextField("Sök i ditt bibliotek", text: $searchText)
                    .font(.system(size: 12))
                    .foregroundStyle(WatchlistColor.primaryText)
                    .autocorrectionDisabled()
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(WatchlistColor.mutedText)
                    }
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 13)
            .frame(height: 44)
            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(WatchlistColor.hairline, lineWidth: 1))

            HStack(spacing: 5) {
                Button {
                    withAnimation(.snappy(duration: 0.2)) { usesPosterGrid = true }
                } label: {
                    Image(systemName: "square.grid.3x3.fill")
                        .foregroundStyle(usesPosterGrid ? WatchlistColor.accent : WatchlistColor.secondaryText)
                        .frame(width: 36, height: 44)
                }
                .accessibilityLabel("Show poster grid")
                .accessibilityValue(usesPosterGrid ? "Vald" : "Inte vald")
                Button {
                    withAnimation(.snappy(duration: 0.2)) { usesPosterGrid = false }
                } label: {
                    Image(systemName: "list.bullet")
                        .foregroundStyle(!usesPosterGrid ? WatchlistColor.accent : WatchlistColor.secondaryText)
                        .frame(width: 32, height: 44)
                }
                .accessibilityLabel("Show list view")
                .accessibilityValue(!usesPosterGrid ? "Vald" : "Inte vald")
            }
            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(WatchlistColor.hairline, lineWidth: 1))

            Menu {
                Button {
                    sortOrder = .recentlyAdded
                } label: {
                    Label("Senast tillagda", systemImage: sortOrder == .recentlyAdded ? "checkmark" : "clock")
                }
                Button {
                    sortOrder = .title
                } label: {
                    Label("Title A–Z", systemImage: sortOrder == .title ? "checkmark" : "textformat")
                }
                Button {
                    sortOrder = .highestRated
                } label: {
                    Label("Highest rated", systemImage: sortOrder == .highestRated ? "checkmark" : "star")
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WatchlistColor.primaryText)
                    .frame(width: 44, height: 44)
                    .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(WatchlistColor.hairline, lineWidth: 1))
            }
            .accessibilityLabel("Sortera bibliotek")
        }
        .padding(.horizontal, 18)
    }

    private func collectionStats(watched: Int, watching: Int, favorites: Int) -> some View {
        HStack(alignment: .center, spacing: 0) {
            statistic(value: watched, label: "SEDDA")
            statDivider
            statistic(value: watching, label: "PÅGÅR")
            statDivider
            statistic(value: favorites, label: "FAVORITER")
        }
        .padding(.vertical, 15)
        .background(WatchlistColor.surface.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 18)
    }

    private var statDivider: some View {
        Rectangle()
            .fill(WatchlistColor.hairline)
            .frame(width: 1, height: 34)
    }

    private func statistic(value: Int, label: String) -> some View {
        VStack(alignment: .center, spacing: 4) {
            Text("\(value)")
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .foregroundStyle(WatchlistColor.primaryText)
                .contentTransition(.numericText())
            Text(label)
                .font(.system(size: 8, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(WatchlistColor.mutedText)
        }
        .frame(maxWidth: .infinity)
    }

    private func mediaKindFilters(resultCount: Int) -> some View {
        HStack(spacing: 8) {
            kindChip("Allt", kind: .all)
            kindChip("Filmer", kind: .movies)
            kindChip("Serier", kind: .series)
            Spacer(minLength: 0)
            Text("\(resultCount) TITLAR")
                .font(.system(size: 8, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(WatchlistColor.mutedText)
        }
        .padding(.horizontal, 20)
    }

    private func kindChip(_ title: String, kind: LibraryKindFilter) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { selectedKind = kind }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(selectedKind == kind ? WatchlistColor.primaryText : WatchlistColor.secondaryText)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(selectedKind == kind ? WatchlistColor.accent.opacity(0.16) : WatchlistColor.surface, in: Capsule())
                .overlay(Capsule().stroke(selectedKind == kind ? WatchlistColor.accent.opacity(0.45) : WatchlistColor.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selectedKind == kind ? .isSelected : [])
    }

    private var statusFilters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip("Alla", isSelected: selectedStatus == nil && !favoritesOnly) {
                    selectedStatus = nil
                }
                ForEach(LibraryStatus.allCases) { status in
                    filterChip(status.title, isSelected: selectedStatus == status && !favoritesOnly) {
                        selectedStatus = status
                        favoritesOnly = false
                    }
                }
                filterChip("Favoriter", isSelected: favoritesOnly) {
                    favoritesOnly.toggle()
                    if favoritesOnly { selectedStatus = nil }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func filterChip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isSelected ? WatchlistColor.primaryText : WatchlistColor.secondaryText)
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .background(isSelected ? WatchlistColor.surfaceElevated : Color.clear, in: Capsule())
                .overlay(Capsule().stroke(isSelected ? WatchlistColor.accent.opacity(0.38) : WatchlistColor.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var noResultsState: some View {
        VStack(spacing: 12) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: 35, weight: .light))
                .foregroundStyle(WatchlistColor.accent)
            Text("No titles found")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText)
            Text("Try changing your search or filters. Your saved titles are still in your library.")
                .font(.system(size: 12))
                .foregroundStyle(WatchlistColor.secondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
            Button {
                searchText = ""
                selectedStatus = nil
                favoritesOnly = false
                selectedKind = .all
            } label: {
                Text("Clear search och filter")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WatchlistColor.accent)
                    .padding(.top, 4)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 38)
        .padding(.vertical, 65)
    }

    private var emptyState: some View {
        let searching = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let title = searching
            ? "Inga matchningar"
            : selectedStatus == nil && !favoritesOnly
                ? "Ditt bibliotek börjar här"
                : favoritesOnly ? "Inga favoriter ännu" : "Inga titlar i den här kategorin"
        let message = searching
            ? "Vi hittar ingen titel eller anteckning som matchar ”\(searchText)”. Prova ett annat sökord."
            : selectedStatus == nil && !favoritesOnly
                ? "Sök efter filmer och serier och lägg till dem i din personliga samling."
                : favoritesOnly ? "Tryck på hjärtat på en titel för att spara den som favorit."
                : "När du ändrar status på en titel visas den här."

        return VStack(spacing: 12) {
            Image(systemName: searching ? "magnifyingglass" : "books.vertical")
                .font(.system(size: 35, weight: .light))
                .foregroundStyle(WatchlistColor.accent)
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(WatchlistColor.secondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
            if searching {
                Button("Clear search") { searchText = "" }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WatchlistColor.accent)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 38)
        .padding(.vertical, 65)
    }
}

private struct LibraryRow: View {
    let entry: LibraryEntry
    let watchedEpisodeCount: Int

    var body: some View {
        HStack(spacing: 13) {
            poster
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WatchlistColor.primaryText)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(entry.mediaKind == "movie" ? "FILM" : "SERIE")
                    if let year = entry.releaseDate?.prefix(4), !year.isEmpty {
                        Text("·")
                        Text(String(year))
                    }
                }
                .font(.system(size: 8, weight: .bold))
                .tracking(1)
                .foregroundStyle(WatchlistColor.mutedText)
                Label(entry.status.title, systemImage: entry.status.symbol)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(WatchlistColor.accent)
                if watchedEpisodeCount > 0 {
                    Label(entry.episodeTotalCount.map { "\(watchedEpisodeCount)/\($0) avsnitt" } ?? "\(watchedEpisodeCount) sedda", systemImage: "checkmark.circle")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(WatchlistColor.secondaryText)
                }
                HStack(spacing: 9) {
                    if let rating = entry.personalRating {
                        Label("\(rating)/10", systemImage: "star.fill")
                            .foregroundStyle(WatchlistColor.accent)
                    }
                    if !entry.personalNotes.isEmpty {
                        Label("Anteckning", systemImage: "note.text")
                            .foregroundStyle(WatchlistColor.secondaryText)
                    }
                }
                .font(.system(size: 9, weight: .medium))
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(WatchlistColor.mutedText)
        }
        .padding(.vertical, 7)
    }

    @ViewBuilder
    private var poster: some View {
        if let url = entry.mediaItem.posterURL {
            LazyImage(url: url) { state in
                if let image = state.image {
                    image.resizable().scaledToFill()
                } else if state.error != nil {
                    posterFailurePlaceholder
                } else {
                    posterPlaceholder
                }
            }
            // The compact list poster renders at 57×82 points; request
            // only enough pixels for a 3× display instead of grid-sized artwork.
            .processors([ImageProcessors.Resize(size: CGSize(width: 180, height: 260), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
            .frame(width: 57, height: 82)
            .clipShape(RoundedRectangle(cornerRadius: 9))
        } else {
            posterPlaceholder
        }
    }

    private var posterPlaceholder: some View {
        RoundedRectangle(cornerRadius: 9)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: entry.mediaKind == "movie" ? "film" : "tv")
                    .foregroundStyle(WatchlistColor.mutedText)
            }
            .frame(width: 57, height: 82)
    }

    private var posterFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 9)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                VStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 13, weight: .medium))
                    Text("Bildfel")
                        .font(.system(size: 7, weight: .medium))
                }
                .foregroundStyle(WatchlistColor.mutedText)
            }
            .frame(width: 57, height: 82)
            .accessibilityLabel("Affischen kunde inte laddas")
    }
}

private struct LibraryPosterTile: View {
    let entry: LibraryEntry
    let watchedEpisodeCount: Int

    @Environment(\.modelContext) private var modelContext
    @AppStorage("watchlist.returnWatch.ids") private var returnWatchIDsRaw = ""
    @State private var pendingRemoval = false
    @State private var actionError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let url = entry.mediaItem.posterURL {
                        LazyImage(url: url) { state in
                            if let image = state.image {
                                image.resizable().scaledToFill()
                            } else if state.error != nil {
                                posterFailurePlaceholder
                            } else {
                                placeholder
                            }
                        }
                        .processors([ImageProcessors.Resize(size: CGSize(width: 240, height: 360), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
                    } else {
                        placeholder
                    }
                }
                .frame(maxWidth: .infinity)
                .aspectRatio(2 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                if entry.isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(7)
                        .background(.black.opacity(0.58), in: Circle())
                        .padding(7)
                }
            }

            Text(entry.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            HStack(spacing: 4) {
                Circle()
                    .fill(entry.status == .watched || entry.status == .watching ? WatchlistColor.accent : WatchlistColor.mutedText)
                    .frame(width: 5, height: 5)
                Text(entry.status.title)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(WatchlistColor.secondaryText)
                if watchedEpisodeCount > 0 {
                    Text(entry.episodeTotalCount.map { "\(watchedEpisodeCount)/\($0) avsnitt" } ?? "\(watchedEpisodeCount) sedda")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(WatchlistColor.mutedText)
                }
                Spacer(minLength: 0)
                if let rating = entry.personalRating {
                    Label("\(rating)", systemImage: "star.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(WatchlistColor.accent)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .contextMenu {
            Button {
                let previousFavorite = entry.isFavorite
                let previousUpdatedAt = entry.dateUpdated
                entry.isFavorite.toggle()
                entry.dateUpdated = .now
                saveChanges {
                    entry.isFavorite = previousFavorite
                    entry.dateUpdated = previousUpdatedAt
                }
            } label: {
                Label(entry.isFavorite ? "Remove favorite" : "Add to favorites",
                      systemImage: entry.isFavorite ? "heart.slash" : "heart")
            }

            Menu("Ändra status") {
                ForEach(LibraryStatus.allCases) { status in
                    Button {
                        let previousStatus = entry.statusRawValue
                        let previousUpdatedAt = entry.dateUpdated
                        let previousReturnWatchIDs = returnWatchIDsRaw
                        entry.status = status
                        if MediaKind.isTelevisionStorageValue(entry.mediaKind) {
                            var ids = Set(returnWatchIDsRaw.split(separator: ",").compactMap { Int($0) })
                            if status == .watched {
                                ids.insert(entry.tmdbID)
                            } else if status == .watching {
                                ids.remove(entry.tmdbID)
                            }
                            returnWatchIDsRaw = ids.sorted().map(String.init).joined(separator: ",")
                        }
                        saveChanges {
                            entry.statusRawValue = previousStatus
                            entry.dateUpdated = previousUpdatedAt
                            returnWatchIDsRaw = previousReturnWatchIDs
                        }
                    } label: {
                        Label(status.title, systemImage: status.symbol)
                    }
                }
            }

            Button(role: .destructive) {
                pendingRemoval = true
            } label: {
                Label("Remove from library", systemImage: "trash")
            }
        }
        .confirmationDialog(
            "Remove titel från biblioteket?",
            isPresented: $pendingRemoval,
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                let previousReturnWatchIDs = returnWatchIDsRaw
                if entry.mediaKind == "tv" || entry.mediaKind == "television" {
                    var ids = Set(returnWatchIDsRaw.split(separator: ",").compactMap { Int($0) })
                    ids.remove(entry.tmdbID)
                    returnWatchIDsRaw = ids.sorted().map(String.init).joined(separator: ",")
                }
                modelContext.delete(entry)
                saveChanges {
                    modelContext.insert(entry)
                    returnWatchIDsRaw = previousReturnWatchIDs
                }
            }
            Button("Avbryt", role: .cancel) {}
        } message: {
            Text("This title will be removed from your library. Recorded viewing history will not be affected.")
        }
        .alert("Kunde inte spara ändringen", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "An unexpected error occurred.")
        }
    }

    private func saveChanges(rollback: () -> Void) {
        do {
            try modelContext.save()
        } catch {
            let saveError = error.localizedDescription
            // Restore only this action. A context-wide rollback could discard
            // unrelated pending edits made elsewhere in the same context.
            rollback()
            actionError = saveError
        }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: entry.mediaKind == "movie" ? "film" : "tv")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }

    private var posterFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 19, weight: .medium))
                    Text("Bildfel")
                        .font(.system(size: 9, weight: .medium))
                }
                .foregroundStyle(WatchlistColor.mutedText)
            }
            .accessibilityLabel("Affischen kunde inte laddas")
    }
}


private enum LibraryKindFilter: Equatable {
    case all
    case movies
    case series
}
