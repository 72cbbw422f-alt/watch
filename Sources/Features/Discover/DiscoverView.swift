import SwiftUI
import SwiftData
import NukeUI
import Nuke

struct DiscoverView: View {
    @AppStorage(DiscoveryMangaPreferences.storageKey) private var showManga = true
    @State private var query = ""
    @State private var selectedKind: MediaKind = .movie
    @State private var results: [MediaItem] = []
    @State private var liveSuggestions: [MediaItem] = []
    @State private var isLoadingSuggestions = false
    @State private var suggestionRequestID = UUID()
    @State private var isSearching = false
    @State private var hasSubmittedSearch = false
    @State private var errorMessage: String?
    @State private var searchRequestID = UUID()
    @State private var trendingItems: [MediaItem] = []
    @State private var isLoadingTrending = false
    @State private var trendingError: String?
    @State private var trendingRequestID = UUID()
    @State private var hasLoggedFirstAppearance = false
    @FocusState private var searchFocused: Bool
    @Query private var libraryEntries: [LibraryEntry]

    private var savedEntriesByStableID: [String: LibraryEntry] {
        Dictionary(
            libraryEntries.map { ($0.stableID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private var visibleTrendingItems: [MediaItem] {
        trendingItems.filter { $0.kind == selectedKind && $0.isAllowedForDiscovery }
    }

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 25) {
                    header
                    // Keep the media scope immediately below the title so Movies
                    // and TV Shows are always available without scrolling past results.
                    mediaPicker
                    searchField
                    if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        liveSearchSuggestions
                    }

                    if let errorMessage {
                        ContentUnavailableView(
                            "Search failed",
                            systemImage: "wifi.exclamationmark",
                            description: Text(errorMessage)
                        )
                        .foregroundStyle(WatchlistColor.secondaryText)
                        Spacer()
                    } else if isSearching {
                        ProgressView("Searching TMDB…")
                            .tint(WatchlistColor.accent)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        discoveryLanding
                    } else if !hasSubmittedSearch {
                        EmptyView()
                    } else if results.isEmpty {
                        emptyState
                        Spacer()
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(results) { item in
                                NavigationLink { MediaDetailView(item: item) } label: {
                                    MediaSearchRow(item: item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.bottom, 28)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { searchFocused = false }
                    .tint(WatchlistColor.accent)
            }
        }
        .navigationDestination(for: MediaItem.self) { item in
            MediaDetailView(item: item)
        }
        .onChange(of: query) { _, _ in
            // Invalidate both submitted searches and live suggestions immediately.
            // Otherwise a previous term can remain visible during the debounce delay.
            searchRequestID = UUID()
            suggestionRequestID = UUID()
            isSearching = false
            isLoadingSuggestions = false
            liveSuggestions = []
            hasSubmittedSearch = false
            results = []
            errorMessage = nil
        }
        .onChange(of: selectedKind) { _, _ in
            // Both submitted results and live suggestions belong to a media type.
            // Invalidate in-flight requests so a response for the previous type
            // cannot repopulate the screen after the picker changes.
            searchRequestID = UUID()
            suggestionRequestID = UUID()
            isSearching = false
            isLoadingSuggestions = false
            hasSubmittedSearch = false
            results = []
            liveSuggestions = []
            errorMessage = nil
        }
        .onAppear {
            guard !hasLoggedFirstAppearance else { return }
            hasLoggedFirstAppearance = true
            WatchlistPerformanceLog.mark("discover.first_appear libraryEntries=\(libraryEntries.count)")
        }
        .task {
            let start = ProcessInfo.processInfo.systemUptime
            await loadTrending()
            WatchlistPerformanceLog.measure("discover.initial_content_ready trending=\(trendingItems.count)", since: start)
        }
        .task(id: "\(query)|\(selectedKind.rawValue)") {
            let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard term.count >= 2 else {
                liveSuggestions = []
                isLoadingSuggestions = false
                return
            }
            do { try await Task.sleep(for: .milliseconds(320)) } catch { return }
            await updateLiveSuggestions(for: term)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 7) {
                Text("YOUR NEXT FAVOURITE")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(2.1)
                    .foregroundStyle(WatchlistColor.accent)
                Text("Discover")
                    .font(.system(size: 33, weight: .bold, design: .serif))
                    .tracking(-0.9)
                    .foregroundStyle(WatchlistColor.primaryText)
                Text("Find your next movie or TV obsession.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(WatchlistColor.secondaryText)
            }

            Spacer(minLength: 0)

            ZStack {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(WatchlistColor.accent.opacity(0.10))
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .stroke(WatchlistColor.accent.opacity(0.27), lineWidth: 1)
                Image(systemName: "sparkles.tv")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(WatchlistColor.accent)
            }
            .frame(width: 56, height: 56)
            .accessibilityHidden(true)
        }
    }

    private var searchField: some View {
        HStack(spacing: 11) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(WatchlistColor.accent)
            TextField("Title, cast member or keyword", text: $query)
                .font(.system(size: 14))
                .foregroundStyle(WatchlistColor.primaryText)
                .focused($searchFocused)
                .submitLabel(.search)
                .onSubmit { Task { await search() } }
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)

            if !query.isEmpty {
                Button {
                    searchRequestID = UUID()
                    isSearching = false
                    query = ""
                    hasSubmittedSearch = false
                    liveSuggestions = []
                    results = []
                    errorMessage = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(WatchlistColor.mutedText)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 15)
        .frame(height: 52)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(WatchlistColor.hairline, lineWidth: 1))
    }

    private var liveSearchSuggestions: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("SUGGESTIONS").font(.system(size: 9, weight: .bold)).tracking(1.3)
                    .foregroundStyle(WatchlistColor.mutedText)
                Spacer()
                if isLoadingSuggestions { ProgressView().controlSize(.mini).tint(WatchlistColor.accent) }
                else if !liveSuggestions.isEmpty {
                    Text("\(liveSuggestions.count) results").font(.system(size: 9, weight: .medium))
                        .foregroundStyle(WatchlistColor.mutedText)
                }
            }.padding(.horizontal, 12).padding(.vertical, 9)
            ForEach(liveSuggestions.prefix(10)) { item in
                NavigationLink { MediaDetailView(item: item) } label: {
                    HStack(spacing: 10) {
                        suggestionPoster(item)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title).font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(WatchlistColor.primaryText).lineLimit(1)
                            HStack(spacing: 6) {
                                Text(item.kind.displayName)
                                if let year = item.releaseDate?.prefix(4), !year.isEmpty { Text("· \(year)") }
                                if item.voteAverage > 0 { Text("· ★ \(String(format: "%.1f", item.voteAverage))") }
                            }.font(.system(size: 9, weight: .medium)).foregroundStyle(WatchlistColor.secondaryText)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.left").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(WatchlistColor.mutedText)
                    }.padding(.horizontal, 11).padding(.vertical, 7).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .background(WatchlistColor.surface.opacity(0.75), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(WatchlistColor.hairline, lineWidth: 1))
    }

    @ViewBuilder
    private func suggestionPoster(_ item: MediaItem) -> some View {
        if let url = item.posterURL {
            LazyImage(url: url) { state in
                if let image = state.image { image.resizable().scaledToFill() }
                else { suggestionPosterPlaceholder(item) }
            }
            // Suggestion rows display this artwork at only 30×44 points.
            // Decode to a bounded 3× thumbnail rather than retaining the full source image.
            .processors([ImageProcessors.Resize(size: CGSize(width: 90, height: 132), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
            .frame(width: 30, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 5))
        } else { suggestionPosterPlaceholder(item) }
    }

    private func suggestionPosterPlaceholder(_ item: MediaItem) -> some View {
        RoundedRectangle(cornerRadius: 5).fill(WatchlistColor.surfaceElevated)
            .overlay(Image(systemName: item.kind == .movie ? "film" : "tv")
                .font(.system(size: 11)).foregroundStyle(WatchlistColor.mutedText))
            .frame(width: 30, height: 44)
    }

    @MainActor
    private func updateLiveSuggestions(for term: String) async {
        guard TMDBConfiguration.isConfigured else { return }
        let requestID = UUID()
        suggestionRequestID = requestID
        isLoadingSuggestions = true
        defer { if suggestionRequestID == requestID { isLoadingSuggestions = false } }
        do {
            let client = TMDBConfiguration.makeClient()
            let fetched = selectedKind == .movie
                ? try await client.searchMovies(query: term)
                : try await client.searchTelevision(query: term)
            guard !Task.isCancelled, suggestionRequestID == requestID,
                  query.trimmingCharacters(in: .whitespacesAndNewlines) == term else { return }
            liveSuggestions = Array(fetched.filter(\.isAllowedForDiscovery).prefix(10))
        } catch {
            guard !Task.isCancelled, suggestionRequestID == requestID else { return }
            liveSuggestions = []
        }
    }

    private var mediaPicker: some View {
        HStack(spacing: 8) {
            kindButton(.movie, title: "Movies", symbol: "film")
            kindButton(.television, title: "TV Shows", symbol: "tv")
            Spacer()
            Button {
                Task { await search() }
            } label: {
                Label("Search", systemImage: "arrow.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(WatchlistColor.background)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(WatchlistColor.accent, in: Capsule())
            }
            .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching)
            .opacity(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
        }
    }

    private func kindButton(_ kind: MediaKind, title: String, symbol: String) -> some View {
        Button {
            searchRequestID = UUID()
            isSearching = false
            selectedKind = kind
            hasSubmittedSearch = false
            results = []
            errorMessage = nil
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Task { await search() }
            }
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(selectedKind == kind ? WatchlistColor.primaryText : WatchlistColor.secondaryText)
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(selectedKind == kind ? WatchlistColor.surfaceElevated : Color.clear, in: Capsule())
                .overlay(Capsule().stroke(selectedKind == kind ? WatchlistColor.hairline : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var discoveryLanding: some View {
        // Build the SwiftData lookup once for this landing view. Keeping this
        // computed property inside the poster ForEach rebuilt the full map
        // separately for each visible trending title.
        let savedEntriesByStableID = self.savedEntriesByStableID
        return VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("TRENDING NOW")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.5)
                        .foregroundStyle(WatchlistColor.accent)
                    Text("Trending Titles")
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                        .foregroundStyle(WatchlistColor.primaryText)
                }
                Spacer()
                Text("THIS WEEK")
                    .font(.system(size: 8, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(WatchlistColor.mutedText)
            }

            if !TMDBConfiguration.isConfigured {
                VStack(alignment: .leading, spacing: 9) {
                    Label("Connect TMDB to discover titles", systemImage: "film.stack")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(WatchlistColor.primaryText)
                    Text("Once connected, current movies and TV shows will appear here with artwork, ratings and release years.")
                        .font(.system(size: 12))
                        .foregroundStyle(WatchlistColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 16))
            } else if isLoadingTrending && trendingItems.isEmpty {
                ProgressView()
                    .tint(WatchlistColor.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 35)
            } else if let trendingError, trendingItems.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Couldn’t load trending titles")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WatchlistColor.primaryText)
                    Text(trendingError)
                        .font(.system(size: 11))
                        .foregroundStyle(WatchlistColor.secondaryText)
                    Button("Try Again") { Task { await loadTrending() } }
                        .font(.system(size: 12, weight: .semibold))
                        .tint(WatchlistColor.accent)
                }
            } else if visibleTrendingItems.isEmpty {
                Text("No trending titles are available right now.")
                    .font(.system(size: 12))
                    .foregroundStyle(WatchlistColor.secondaryText)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(visibleTrendingItems.prefix(20)) { item in
                            NavigationLink { MediaDetailView(item: item) } label: {
                                DiscoverPosterTile(
                                    item: item,
                                    savedEntry: savedEntriesByStableID[item.stableID]
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.trailing, 20)
                }
                .contentMargins(.trailing, -20)
            }

            if showManga {
                MangaDiscoverSection()
            }

            HStack(spacing: 10) {
                Image(systemName: selectedKind == .movie ? "film" : "tv")
                    .font(.system(size: 16))
                    .foregroundStyle(WatchlistColor.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(selectedKind == .movie ? "Find your next movie night" : "Find your next series")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WatchlistColor.primaryText)
                    Text("Search by title, cast or genre")
                        .font(.system(size: 10))
                        .foregroundStyle(WatchlistColor.secondaryText)
                }
                Spacer()
            }
            .padding(.top, 4)
        }
        .padding(.top, 4)
    }

    @MainActor
    private func loadTrending() async {
        guard TMDBConfiguration.isConfigured else { return }

        let requestID = UUID()
        trendingRequestID = requestID
        isLoadingTrending = true
        trendingError = nil

        defer {
            if trendingRequestID == requestID {
                isLoadingTrending = false
            }
        }

        do {
            let requestStart = ProcessInfo.processInfo.systemUptime
            let results = try await TMDBTrendingCache.shared.load(using: TMDBConfiguration.makeClient())
            WatchlistPerformanceLog.measure("discover.trending.request_complete results=\(results.count)", since: requestStart)
            guard !Task.isCancelled, trendingRequestID == requestID else { return }
            trendingItems = results.filter(\.isAllowedForDiscovery)
        } catch {
            guard !Task.isCancelled, trendingRequestID == requestID else { return }
            trendingError = error.localizedDescription
        }
    }

    private var emptyState: some View {
        let hasSearchTerm = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(spacing: 13) {
            Image(systemName: hasSearchTerm ? "film.slash" : "sparkle.magnifyingglass")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(WatchlistColor.accent)
            Text(hasSearchTerm ? "No Results" : "What are you in the mood for?")
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(WatchlistColor.primaryText)
            Text(hasSearchTerm
                 ? "No \(selectedKind == .movie ? "movies" : "TV shows") found for “\(query)”. Try another title or spelling."
                 : "Search for a movie or TV show and build your own watchlist.")
                .font(.system(size: 12))
                .foregroundStyle(WatchlistColor.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
            if !TMDBConfiguration.isConfigured {
                Text("TMDB is not configured yet. Add your access token as described in TMDB_SETUP.md.")
                    .font(.system(size: 10))
                    .foregroundStyle(WatchlistColor.warmHighlight)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 62)
    }

    @MainActor
    private func search() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else {
            searchFocused = false
            return
        }
        searchFocused = false

        let requestID = UUID()
        let requestedKind = selectedKind
        searchRequestID = requestID
        hasSubmittedSearch = true
        isSearching = true
        errorMessage = nil

        defer {
            if searchRequestID == requestID {
                isSearching = false
            }
        }

        do {
            let fetchedResults = requestedKind == .movie
                ? try await TMDBConfiguration.makeClient().searchMovies(query: term)
                : try await TMDBConfiguration.makeClient().searchTelevision(query: term)

            // Ignore stale responses if the user cleared the query, changed media type,
            // or started a newer search while this request was in flight.
            guard !Task.isCancelled, searchRequestID == requestID else { return }
            results = fetchedResults.filter(\.isAllowedForDiscovery)
        } catch {
            guard !Task.isCancelled, searchRequestID == requestID else { return }
            errorMessage = error.localizedDescription
        }
    }
}

private struct MediaSearchRow: View {
    let item: MediaItem

    var body: some View {
        HStack(spacing: 13) {
            poster
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title.isEmpty ? "Unknown Title" : item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WatchlistColor.primaryText)
                    .lineLimit(2)
                HStack(spacing: 7) {
                    Text(item.kind.displayName.uppercased())
                    if let year = item.releaseDate?.prefix(4), !year.isEmpty {
                        Text("·")
                        Text(String(year))
                    }
                    if item.voteAverage > 0 {
                        Text("·")
                        Label(String(format: "%.1f", item.voteAverage), systemImage: "star.fill")
                    }
                }
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(WatchlistColor.secondaryText)
                Text(item.overview.isEmpty ? "No description available." : item.overview)
                    .font(.system(size: 10))
                    .foregroundStyle(WatchlistColor.secondaryText)
                    .lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7)
    }

    @ViewBuilder
    private var poster: some View {
        if let url = item.posterURL {
            LazyImage(url: url) { state in
                if let image = state.image {
                    image.resizable().scaledToFill()
                } else if state.error != nil {
                    posterFailurePlaceholder
                } else {
                    posterPlaceholder
                }
            }
            .processors([ImageProcessors.Resize(size: CGSize(width: 192, height: 282), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
            .frame(width: 64, height: 94)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        } else {
            posterPlaceholder
        }
    }

    private var posterPlaceholder: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: item.kind == .movie ? "film" : "tv")
                    .foregroundStyle(WatchlistColor.mutedText)
            }
            .frame(width: 64, height: 94)
    }

    private var posterFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                VStack(spacing: 4) {
                    Image(systemName: "photo.badge.exclamationmark")
                    Text("Artwork Unavailable")
                        .font(.system(size: 7, weight: .medium))
                }
                .foregroundStyle(WatchlistColor.mutedText)
            }
            .frame(width: 64, height: 94)
    }
}
 
private struct DiscoverPosterTile: View {
    let item: MediaItem
    let savedEntry: LibraryEntry?

    @Environment(\.modelContext) private var modelContext
    @State private var actionError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Group {
                if let url = item.posterURL {
                    LazyImage(url: url) { state in
                        if let image = state.image {
                            image.resizable().scaledToFill()
                        } else if state.error != nil {
                            artworkFailurePlaceholder
                        } else {
                            placeholder
                        }
                    }
                    .processors([ImageProcessors.Resize(size: CGSize(width: 378, height: 552), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
                } else {
                    placeholder
                }
            }
            .frame(width: 126, height: 184)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            Text(item.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText)
                .lineLimit(2)
                .frame(width: 126, alignment: .leading)
            HStack(spacing: 5) {
                if item.voteAverage > 0 {
                    Label(String(format: "%.1f", item.voteAverage), systemImage: "star.fill")
                }
                if let year = item.releaseDate?.prefix(4), !year.isEmpty {
                    Text(String(year))
                }
            }
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(WatchlistColor.secondaryText)
        }
        .frame(width: 126, alignment: .leading)
        .contentShape(Rectangle())
        .contextMenu {
            Button {
                toggleFavorite()
            } label: {
                Label(savedEntry?.isFavorite == true ? "Remove from Favourites" : "Add to Favourites",
                      systemImage: savedEntry?.isFavorite == true ? "heart.slash" : "heart")
            }

            Menu("Change Status") {
                ForEach(LibraryStatus.allCases) { status in
                    Button {
                        setStatus(status)
                    } label: {
                        Label(status.title, systemImage: status.symbol)
                    }
                }
            }

            if savedEntry != nil {
                Button(role: .destructive) {
                    removeFromLibrary()
                } label: {
                    Label("Remove from My List", systemImage: "trash")
                }
            }
        }
        .alert("Couldn’t Save Changes", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "An unexpected error occurred.")
        }
    }

    private func toggleFavorite() {
        let entry = savedEntry ?? LibraryEntry(item: item)
        let isNew = savedEntry == nil
        let previousFavorite = entry.isFavorite
        let previousUpdatedAt = entry.dateUpdated
        if isNew { modelContext.insert(entry) }
        entry.isFavorite.toggle()
        entry.dateUpdated = .now
        do {
            try modelContext.save()
            actionError = nil
        } catch {
            if isNew { modelContext.delete(entry) }
            else {
                entry.isFavorite = previousFavorite
                entry.dateUpdated = previousUpdatedAt
            }
            actionError = error.localizedDescription
        }
    }

    private func setStatus(_ status: LibraryStatus) {
        let entry = savedEntry ?? LibraryEntry(item: item, status: status)
        let isNew = savedEntry == nil
        let previousStatus = entry.statusRawValue
        let previousUpdatedAt = entry.dateUpdated
        if isNew { modelContext.insert(entry) }
        entry.status = status
        entry.dateUpdated = .now
        do {
            try modelContext.save()
            actionError = nil
        } catch {
            if isNew { modelContext.delete(entry) }
            else {
                entry.statusRawValue = previousStatus
                entry.dateUpdated = previousUpdatedAt
            }
            actionError = error.localizedDescription
        }
    }

    private func removeFromLibrary() {
        guard let entry = savedEntry else { return }
        modelContext.delete(entry)
        do {
            try modelContext.save()
            actionError = nil
        } catch {
            modelContext.insert(entry)
            actionError = error.localizedDescription
        }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: item.kind == .movie ? "film" : "tv")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }

    private var artworkFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 20, weight: .light))
                    Text("Artwork Unavailable")
                        .font(.system(size: 8, weight: .medium))
                }
                .foregroundStyle(WatchlistColor.mutedText)
            }
    }
}
