import SwiftUI
import SwiftData
import NukeUI
import Nuke
import WebKit

enum TMDBReleaseDateFormatting {
    /// TMDB release dates are calendar dates, not instants. Keep parsing and
    /// display in UTC so the user's timezone cannot shift the displayed day.
    static func displayDate(from isoDate: String) -> String? {
        let input = DateFormatter()
        input.locale = Locale(identifier: "en_US_POSIX")
        input.calendar = Calendar(identifier: .gregorian)
        input.timeZone = TimeZone(secondsFromGMT: 0)
        input.dateFormat = "yyyy-MM-dd"
        input.isLenient = false

        guard let date = input.date(from: isoDate),
              input.string(from: date) == isoDate else { return nil }

        let output = DateFormatter()
        output.locale = Locale(identifier: "sv_SE")
        output.calendar = Calendar(identifier: .gregorian)
        output.timeZone = TimeZone(secondsFromGMT: 0)
        output.dateStyle = .long
        return output.string(from: date)
    }
}

struct MediaDetailView: View {
    let item: MediaItem
    @Environment(\.dismiss) private var dismiss

    @Environment(\.modelContext) private var modelContext
    @Query private var libraryEntries: [LibraryEntry]
    @Query private var episodeProgressEntries: [EpisodeProgress]
    @State private var watchedEpisodeIDs = Set<String>()
    @State private var watchedCountsBySeason: [Int: Int] = [:]
    @Query private var movieWatchEvents: [MovieWatchEvent]
    @Query private var importedWorkRatings: [ImportedWorkRating]
    @Query(sort: \CustomList.name) private var customLists: [CustomList]
    @Query private var customListItems: [CustomListItem]
    @State private var persistenceError: String?
    @State private var isStatusPickerPresented = false
    @State private var pendingLibraryRemoval: LibraryEntry?
    @State private var titleDetails: TMDBTitleDetails?
    @State private var mdblistRatings: [MDBListRating] = []
    @State private var isLoadingMDBListRatings = false
    @State private var hasLoadedMDBListRatings = false
    @State private var mdblistRatingsError: String?
    @State private var isLoadingTitleDetails = false
    @State private var hasLoadedTitleDetails = false
    @State private var titleDetailsError: String?
    @State private var televisionSeasons: [TVSeason] = []
    @State private var nextEpisodeToAir: TVNextEpisode?
    @State private var lastEpisodeToAir: TVNextEpisode?
    @State private var episodesBySeason: [Int: [TVEpisode]] = [:]
    @State private var expandedSeason: Int?
    @State private var isLoadingSeasons = false
    @State private var loadingSeasonNumber: Int?
    @State private var seasonError: String?
    @State private var seasonEpisodeErrors: [Int: String] = [:]
    @State private var similarItems: [MediaItem] = []
    @State private var castMembers: [TMDBCastMember] = []
    @State private var productionCrew: [TMDBCrewMember] = []
    @State private var selectedCastMember: TMDBCastMember?
    @State private var isLoadingCredits = false
    @State private var hasLoadedCredits = false
    @State private var creditsError: String?
    @State private var isLoadingSimilar = false
    @State private var hasLoadedSimilar = false
    @State private var similarError: String?
    @State private var tmdbVideos: [TMDBVideo] = []
    @State private var isLoadingVideos = false
    @State private var videosError: String?
    @State private var hasLoadedVideos = false
    @State private var tmdbReviews: [TMDBReview] = []
    @State private var isLoadingReviews = false
    @State private var reviewsError: String?
    @State private var hasLoadedReviews = false
    @State private var reviewPage = 1
    @State private var totalReviewPages = 1
    @State private var failedReviewPage: Int?
    @State private var expandedReviewIDs: Set<String> = []
    @State private var selectedTrailerID: String?
    @State private var watchProviderResult: TMDBWatchProviderResult?
    @State private var isLoadingWatchProviders = false
    @State private var watchProvidersError: String?
    @State private var hasLoadedWatchProviders = false
    @State private var selectedProviderCountry = "SE"
    @State private var providerRequestID = UUID()
    @State private var optimisticWatchedStates: [String: Bool] = [:]
    @State private var pendingEpisodeWrites: Set<String> = []
    @AppStorage("watchlist.returnWatch.ids") private var returnWatchIDsRaw = ""

    init(item: MediaItem) {
        self.item = item
        let stableID = item.stableID
        let mediaID = item.id
        if item.kind == .television {
            // Older Seenr imports used "tv-<id>" while current MediaItem IDs use
            // "television-<id>". Match the persisted media record by TMDB identity
            // so metadata repair and detail actions still find legacy entries.
            _libraryEntries = Query(filter: #Predicate<LibraryEntry> {
                $0.tmdbID == mediaID && ($0.mediaKind == "tv" || $0.mediaKind == "television")
            })
            let legacyStableID = "tv-\(mediaID)"
            _customListItems = Query(filter: #Predicate<CustomListItem> {
                $0.mediaStableID == stableID || $0.mediaStableID == legacyStableID
            })
        } else {
            _libraryEntries = Query(filter: #Predicate<LibraryEntry> {
                $0.tmdbID == mediaID && $0.mediaKind == "movie"
            })
            _customListItems = Query(filter: #Predicate<CustomListItem> { $0.mediaStableID == stableID })
        }
        _episodeProgressEntries = Query(filter: #Predicate<EpisodeProgress> { $0.seriesID == mediaID && $0.isWatched }, sort: \EpisodeProgress.dateUpdated, order: .reverse)
        _movieWatchEvents = Query(filter: #Predicate<MovieWatchEvent> { $0.tmdbID == mediaID })
        _importedWorkRatings = Query(filter: #Predicate<ImportedWorkRating> { $0.seriesID == mediaID })
    }

    private var watchedEpisodeSnapshotKey: String {
        let latestUpdate = episodeProgressEntries.first?.dateUpdated.timeIntervalSince1970 ?? 0
        let seasonKey = televisionSeasons.map(\.seasonNumber).sorted().map(String.init).joined(separator: ",")
        return "\(episodeProgressEntries.count)#\(latestUpdate)#\(seasonKey)"
    }

    private func rebuildWatchedEpisodeSnapshot() {
        let regularSeasonNumbers = Set(televisionSeasons.map(\.seasonNumber))
        let watchedEntries = episodeProgressEntries.filter {
            regularSeasonNumbers.contains($0.seasonNumber)
        }
        let persistedIDs = Set(watchedEntries.map(\.stableID))

        // Retain optimistic values until the SwiftData query reflects the save.
        // Once the persisted state matches, the temporary override is no longer needed.
        for (id, watched) in Array(optimisticWatchedStates) {
            if persistedIDs.contains(id) == watched {
                optimisticWatchedStates[id] = nil
            }
        }

        watchedEpisodeIDs = persistedIDs
        watchedCountsBySeason = Dictionary(
            grouping: watchedEntries,
            by: \.seasonNumber
        ).mapValues(\.count)

        for (id, watched) in optimisticWatchedStates {
            guard persistedIDs.contains(id) != watched,
                  let seasonNumber = Self.seasonNumber(fromEpisodeStableID: id),
                  regularSeasonNumbers.contains(seasonNumber) else { continue }
            if watched {
                watchedEpisodeIDs.insert(id)
                watchedCountsBySeason[seasonNumber, default: 0] += 1
            } else {
                watchedEpisodeIDs.remove(id)
                watchedCountsBySeason[seasonNumber] = max(0, watchedCountsBySeason[seasonNumber, default: 0] - 1)
            }
        }
    }

    private static func seasonNumber(fromEpisodeStableID id: String) -> Int? {
        let components = id.split(separator: "-")
        guard components.count == 4,
              components[0] == "tv",
              let season = Int(components[2].dropFirst()) else { return nil }
        return season
    }

    private func setOptimisticWatchedState(
        _ watched: Bool,
        for episode: TVEpisode,
        keepOverride: Bool = true
    ) {
        let id = EpisodeProgress.makeStableID(
            seriesID: item.id,
            seasonNumber: episode.seasonNumber,
            episodeNumber: episode.episodeNumber
        )
        let wasWatched = watchedEpisodeIDs.contains(id)
        if wasWatched != watched && keepOverride {
            optimisticWatchedStates[id] = watched
        } else {
            // No-op writes and failed writes must not leave stale overrides behind.
            optimisticWatchedStates[id] = nil
        }
        guard wasWatched != watched else { return }

        if watched {
            watchedEpisodeIDs.insert(id)
            watchedCountsBySeason[episode.seasonNumber, default: 0] += 1
        } else {
            watchedEpisodeIDs.remove(id)
            watchedCountsBySeason[episode.seasonNumber] = max(
                0,
                watchedCountsBySeason[episode.seasonNumber, default: 0] - 1
            )
        }
    }

    var body: some View {
        ZStack {
            DetailPalette.background.ignoresSafeArea()

            GeometryReader { geometry in
                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 29) {
                    artworkHeader
                    detailSectionNavigation { section in
                        withAnimation(.easeInOut(duration: 0.35)) {
                            scrollProxy.scrollTo(section, anchor: .top)
                        }
                    }
                    libraryActions
                        .id("detail-overview")
                    titleMetadataSection
                        .task { await loadTitleDetails() }
                    castSection
                        .task { await loadCredits() }
                        .id("detail-cast")
                    PersonalReviewSection(
                        rating: libraryEntry?.personalRating,
                        notes: libraryEntry?.personalNotes ?? "",
                        onRatingChange: updatePersonalRating,
                        onNotesSave: updatePersonalNotes
                    )
                    .padding(.horizontal, 20)
                    if item.kind == .television {
                        upNextSection
                        televisionSeasonsSection(watchedEpisodeIDs: watchedEpisodeIDs, watchedCountsBySeason: watchedCountsBySeason)
                            .task { await loadTelevisionSeasons() }
                            .id("detail-episodes")
                    }
                    tmdbReviewsSection
                        .task { await loadReviews() }
                        .id("detail-reviews")
                    addToCustomListSection
                    watchProvidersSection
                        .task(id: selectedProviderCountry) { await loadWatchProviders(country: selectedProviderCountry) }
                        .id("detail-streaming")
                    movieHistorySection
                    trailersSection
                        .task { await loadVideos() }
                        .id("detail-trailers")
                    productionCreditsSection
                        .id("detail-crew")
                    similarTitlesSection
                        .task { await loadSimilarTitles() }
                        .id("detail-similar")
                    sourceNote
                        }
                        .frame(width: geometry.size.width, alignment: .leading)
                        .padding(.bottom, 120)
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                }
            }
        }
        .sheet(item: $selectedCastMember) { member in
            PersonProfileSheet(member: member)
        }
        .sheet(isPresented: $isStatusPickerPresented) {
            statusPickerSheet
                .presentationDetents([.height(390)])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(26)
        }
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: watchedEpisodeSnapshotKey) {
            await Task.yield()
            guard !Task.isCancelled else { return }
            rebuildWatchedEpisodeSnapshot()
        }
        .task(id: item.stableID) {
            // Test B: skip automatic saved-metadata repair on detail entry.
            // This isolates the entry-time TMDB request and SwiftData save.
        }
        .alert("Kunde inte spara ändringen", isPresented: Binding(
            get: { persistenceError != nil },
            set: { if !$0 { persistenceError = nil } }
        )) {
            Button("OK", role: .cancel) { persistenceError = nil }
        } message: {
            Text(persistenceError ?? "Ett oväntat fel uppstod.")
        }
    }

    private func detailSectionNavigation(action: @escaping (String) -> Void) -> some View {
        let sections: [(String, String, String)] = [
            ("ÖVERSIKT", "detail-overview", "info.circle"),
            ("VAR DU KAN SE", "detail-streaming", "play.tv"),
            ("TRAILER", "detail-trailers", "play.rectangle"),
            ("RECENSIONER", "detail-reviews", "text.quote"),
            ("ROLLISTA", "detail-cast", "person.2"),
            ("PRODUKTION", "detail-crew", "clapperboard")
        ] + (item.kind == .television ? [("AVSNITT", "detail-episodes", "list.bullet")] : [])
          + [("LIKNANDE", "detail-similar", "sparkles")]

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                ForEach(sections.indices, id: \.self) { index in
                    let section = sections[index]
                    Button {
                        action(section.1)
                    } label: {
                        Label(section.0, systemImage: section.2)
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.7)
                            .foregroundStyle(DetailPalette.primaryText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(DetailPalette.surfaceElevated, in: Capsule())
                            .overlay(Capsule().stroke(DetailPalette.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.top, -12)
        .accessibilityLabel("Navigera på detaljsidan")
    }

    private var artworkHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                GeometryReader { proxy in
                    Group {
                        if let url = item.backdropURL {
                            LazyImage(url: url) { state in
                                if let image = state.image {
                                    image.resizable().scaledToFill()
                                        .frame(width: proxy.size.width, height: proxy.size.height)
                                        .clipped()
                                } else if state.error != nil {
                                    artworkLoadFailurePlaceholder
                                } else {
                                    backdropPlaceholder
                                }
                            }
                            .processors([ImageProcessors.Resize(size: CGSize(width: 1170, height: 900), contentMode: .aspectFill)])
                            .onDisappear(.lowerPriority)
                        } else {
                            backdropPlaceholder
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                }
                .frame(height: 390)

                LinearGradient(
                    stops: [
                        .init(color: Color(hex: 0x0D1726).opacity(0.28), location: 0),
                        .init(color: Color(hex: 0x101D2D).opacity(0.08), location: 0.30),
                        .init(color: Color(hex: 0x101D2D).opacity(0.48), location: 0.58),
                        .init(color: Color(hex: 0x0D1726).opacity(0.94), location: 0.86),
                        .init(color: DetailPalette.background, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 7) {
                        Image(systemName: "sparkle")
                            .font(.system(size: 9, weight: .bold))
                        Text(item.kind == .movie ? "UPPTÄCK FILMEN" : "UPPTÄCK SERIEN")
                            .font(.system(size: 9, weight: .heavy))
                            .tracking(2.4)
                    }
                    .foregroundStyle(DetailPalette.accent)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial.opacity(0.72), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.16), lineWidth: 1))

                    Text(item.title)
                        .font(.system(size: 37, weight: .bold, design: .serif))
                        .tracking(-1.0)
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(3)
                        .minimumScaleFactor(0.76)

                    HStack(spacing: 8) {
                        if let year = item.releaseDate?.prefix(4), !year.isEmpty {
                            heroMetadataChip(String(year))
                        }
                        heroMetadataChip(item.kind == .movie ? "FILM" : "TV-SERIE")
                        if item.voteAverage > 0 {
                            Label(String(format: "%.1f", item.voteAverage), systemImage: "star.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(.white.opacity(0.13), in: Capsule())
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 390)
            .clipped()

            HStack(alignment: .top, spacing: 15) {
                poster
                    .frame(width: 94, height: 141)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.12), lineWidth: 1))
                    .shadow(color: .black.opacity(0.38), radius: 16, y: 7)
                    .offset(y: -24)
                    .padding(.bottom, -24)

                VStack(alignment: .leading, spacing: 8) {
                    Text(item.kind == .movie ? "FILMFAKTA" : "SERIEFAKTA")
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(1.7)
                        .foregroundStyle(DetailPalette.accent)
                    Text(item.overview.isEmpty ? "Upptäck mer om titeln, rollistan och var den finns att streama." : item.overview)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(DetailPalette.secondaryText)
                        .lineLimit(4)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heroMetadataChip(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 8, weight: .bold))
            .tracking(1)
            .foregroundStyle(.white.opacity(0.88))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.white.opacity(0.10), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))
    }

    @ViewBuilder
    private var poster: some View {
        if let url = item.posterURL {
            LazyImage(url: url) { state in
                if let image = state.image {
                    image.resizable().scaledToFill()
                } else if state.error != nil {
                    artworkLoadFailurePlaceholder
                } else {
                    posterPlaceholder
                }
            }
            .processors([ImageProcessors.Resize(size: CGSize(width: 282, height: 423), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
            .frame(width: 94, height: 141)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.white.opacity(0.16), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        } else {
            posterPlaceholder
        }
    }

    private var artworkLoadFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(DetailPalette.surfaceElevated)
            .overlay {
                VStack(spacing: 5) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 19, weight: .light))
                    Text("Bilden kunde inte laddas")
                        .font(.system(size: 8, weight: .medium))
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(DetailPalette.mutedText)
                .padding(6)
            }
    }

    private var posterPlaceholder: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(DetailPalette.surfaceElevated)
            .overlay {
                Image(systemName: item.kind == .movie ? "film" : "tv")
                    .font(.system(size: 25, weight: .light))
                    .foregroundStyle(DetailPalette.mutedText)
            }
            .frame(width: 94, height: 141)
    }

    private var backdropPlaceholder: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [Color(hex: 0x263C57), DetailPalette.background, Color(hex: 0x101A28)],
                    startPoint: .topTrailing,
                    endPoint: .bottomLeading
                )
            )
            .overlay(alignment: .topTrailing) {
                Circle()
                    .fill(DetailPalette.accent.opacity(0.16))
                    .frame(width: 180, height: 180)
                    .blur(radius: 55)
                    .offset(x: 45, y: -30)
            }
    }





    @ViewBuilder
    private var watchProvidersSection: some View {
        if watchProviderResult == nil && !hasLoadedWatchProviders && watchProvidersError == nil {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel("VAR DU KAN SE")
                Text("Hämtar streamingalternativ …")
                    .font(.system(size: 11))
                    .foregroundStyle(DetailPalette.secondaryText)
                ProgressView().tint(DetailPalette.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .padding(.horizontal, 20)
        } else if hasLoadedWatchProviders || watchProvidersError != nil {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        sectionLabel("VAR DU KAN SE")
                        Text("STREAMING, HYRA OCH KÖP")
                            .font(.system(size: 8, weight: .bold))
                            .tracking(1.2)
                            .foregroundStyle(DetailPalette.mutedText)
                    }
                    Spacer()
                    Menu {
                        ForEach(providerCountries, id: \.code) { country in
                            Button {
                                selectedProviderCountry = country.code
                            } label: {
                                if selectedProviderCountry == country.code {
                                    Label(country.name, systemImage: "checkmark")
                                } else {
                                    Text(country.name)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "globe.europe.africa")
                                .font(.system(size: 9, weight: .bold))
                            Text(providerCountries.first(where: { $0.code == selectedProviderCountry })?.name.uppercased() ?? selectedProviderCountry)
                                .font(.system(size: 9, weight: .heavy))
                                .tracking(0.8)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .foregroundStyle(DetailPalette.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(DetailPalette.accent.opacity(0.10), in: Capsule())
                    }
                }

                if let result = watchProviderResult, result.hasAnyProvider {
                    providerGroup(title: "STREAMING", providers: result.flatrate ?? [], link: result.link)
                    providerGroup(title: "GRATIS", providers: result.free ?? [], link: result.link)
                    providerGroup(title: "MED REKLAM", providers: result.ads ?? [], link: result.link)
                    providerGroup(title: "HYR", providers: result.rent ?? [], link: result.link)
                    providerGroup(title: "KÖP", providers: result.buy ?? [], link: result.link)
                    if let link = result.link {
                        Link(destination: link) {
                            HStack(spacing: 6) {
                                Text("Visa alla alternativ")
                                Image(systemName: "arrow.up.right")
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DetailPalette.accent)
                        }
                    }
                } else if watchProvidersError == nil {
                    Text("Vi hittar inga aktuella streamingalternativ i \(providerCountries.first(where: { $0.code == selectedProviderCountry })?.name ?? selectedProviderCountry) för den här titeln.")
                        .font(.system(size: 12))
                        .foregroundStyle(DetailPalette.secondaryText)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 14))
                }

                if let watchProvidersError {
                    Text(watchProvidersError)
                        .font(.system(size: 11))
                        .foregroundStyle(DetailPalette.secondaryText)
                    Button("Försök igen") {
                        Task { await loadWatchProviders(country: selectedProviderCountry) }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DetailPalette.accent)
                }
                Text("Tillgänglighet kan ändras. Uppgifterna kommer från TMDB.")
                    .font(.system(size: 9))
                    .foregroundStyle(DetailPalette.mutedText)
            }
            .padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private func providerGroup(title: String, providers: [TMDBWatchProvider], link: URL?) -> some View {
        if !providers.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(DetailPalette.secondaryText)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(providers) { provider in
                            let tile = VStack(spacing: 5) {
                                Group {
                                    if let logoURL = provider.logoURL {
                                        LazyImage(url: logoURL) { state in
                                            if let image = state.image {
                                                image.resizable().scaledToFit()
                                            } else if state.error != nil {
                                                artworkLoadFailurePlaceholder
                                            } else {
                                                providerLogoPlaceholder
                                            }
                                        }
                                        .onDisappear(.lowerPriority)
                                    } else {
                                        providerLogoPlaceholder
                                    }
                                }
                                .frame(width: 48, height: 48)
                                .background(Color.white.opacity(0.96), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(DetailPalette.hairline, lineWidth: 1))
                                Text(provider.providerName)
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(DetailPalette.primaryText)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .frame(width: 66, height: 25, alignment: .top)
                            }
                            if let link {
                                Link(destination: link) {
                                    tile
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Se \(provider.providerName) på TMDB")
                            } else {
                                tile
                                    .accessibilityLabel(provider.providerName)
                            }
                        }
                    }
                }
            }
        }
    }

    private var providerLogoPlaceholder: some View {
        RoundedRectangle(cornerRadius: 11)
            .fill(DetailPalette.surfaceElevated)
            .overlay {
                Image(systemName: "play.rectangle")
                    .font(.system(size: 17))
                    .foregroundStyle(DetailPalette.mutedText)
            }
    }

    private let providerCountries: [(code: String, name: String)] = [
        ("SE", "Sverige"), ("US", "USA"), ("GB", "Storbritannien"),
        ("DE", "Tyskland"), ("FR", "Frankrike"), ("ES", "Spanien"),
        ("IT", "Italien"), ("NL", "Nederländerna"), ("NO", "Norge"),
        ("DK", "Danmark"), ("FI", "Finland"), ("BE", "Belgien"),
        ("AT", "Österrike"), ("PL", "Polen"), ("PT", "Portugal"),
        ("CH", "Schweiz"), ("IE", "Irland")
    ]

    @MainActor
    private func loadWatchProviders(country: String) async {
        guard TMDBConfiguration.isConfigured else {
            watchProvidersError = "Lägg till din TMDB-token för att visa streamingtjänster."
            return
        }
        let loadStart = ProcessInfo.processInfo.systemUptime
        let requestID = UUID()
        providerRequestID = requestID
        isLoadingWatchProviders = true
        hasLoadedWatchProviders = false
        watchProvidersError = nil
        watchProviderResult = nil
        defer {
            if providerRequestID == requestID { isLoadingWatchProviders = false }
        }
        do {
            let result = try await TMDBConfiguration.makeClient().watchProviders(for: item, country: country)
            guard !Task.isCancelled, providerRequestID == requestID, selectedProviderCountry == country else { return }
            watchProviderResult = result
            hasLoadedWatchProviders = true
            WatchlistPerformanceLog.measure("detail.watch_providers.ready country=\(country) hasResult=\(result.map { _ in true } ?? false)", since: loadStart)
        } catch {
            guard !Task.isCancelled, providerRequestID == requestID, selectedProviderCountry == country else { return }
            watchProvidersError = "Streaminginformationen kunde inte hämtas just nu."
            WatchlistPerformanceLog.measure("detail.watch_providers.failed country=\(country)", since: loadStart)
        }
    }

    @ViewBuilder
    private var trailersSection: some View {
        if (!hasLoadedVideos || isLoadingVideos) && tmdbVideos.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel("TRAILERS & VIDEOKLIPP")
                ProgressView().tint(DetailPalette.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
            }
            .padding(.horizontal, 20)
        } else if hasLoadedVideos || videosError != nil {
            VStack(alignment: .leading, spacing: 13) {
                sectionLabel("TRAILERS & VIDEOKLIPP")
                if tmdbVideos.isEmpty && videosError == nil {
                    Text("Ingen trailer finns tillgänglig för den här titeln ännu.")
                        .font(.system(size: 12))
                        .foregroundStyle(DetailPalette.secondaryText)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 14))
                }
                ForEach(tmdbVideos) { video in
                    if video.site == "YouTube" {
                        Button {
                            withAnimation(.snappy(duration: 0.25)) {
                                selectedTrailerID = selectedTrailerID == video.id ? nil : video.id
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: selectedTrailerID == video.id ? "pause.fill" : "play.fill")
                                    .font(.system(size: 19, weight: .semibold))
                                    .foregroundStyle(DetailPalette.accent)
                                    .frame(width: 76, height: 54)
                                    .background(DetailPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(video.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(DetailPalette.primaryText).lineLimit(2)
                                    Text("\(video.type) · YouTube · \(video.official ? "Officiell" : "Video")").font(.system(size: 10)).foregroundStyle(DetailPalette.secondaryText)
                                }
                                Spacer()
                                Image(systemName: "chevron.down").foregroundStyle(DetailPalette.mutedText)
                            }
                            .padding(12)
                            .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 15))
                        }
                        .buttonStyle(.plain)
                        if selectedTrailerID == video.id {
                            InlineYouTubePlayer(videoKey: video.key)
                                .frame(height: 215)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    } else if let url = video.playbackURL {
                        Link(video.name, destination: url)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DetailPalette.accent)
                    }
                }
                if let videosError {
                    Text(videosError)
                        .font(.system(size: 11))
                        .foregroundStyle(DetailPalette.secondaryText)
                    Button("Försök igen") {
                        Task { await loadVideos() }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DetailPalette.accent)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    @MainActor
    private func loadVideos() async {
        guard !isLoadingVideos, (!hasLoadedVideos || videosError != nil) else { return }
        guard TMDBConfiguration.isConfigured else {
            videosError = "Lägg till din TMDB-token för att visa trailers."
            hasLoadedVideos = true
            return
        }
        let loadStart = ProcessInfo.processInfo.systemUptime
        isLoadingVideos = true
        videosError = nil
        defer { isLoadingVideos = false }
        do {
            let videos = try await TMDBConfiguration.makeClient().videos(for: item)
            guard !Task.isCancelled else { return }
            tmdbVideos = videos
            hasLoadedVideos = true
            WatchlistPerformanceLog.measure("detail.videos.ready count=\(videos.count)", since: loadStart)
        } catch {
            guard !Task.isCancelled else { return }
            videosError = "Videoklippen kunde inte hämtas just nu."
            hasLoadedVideos = true
            WatchlistPerformanceLog.measure("detail.videos.failed", since: loadStart)
        }
    }

    @ViewBuilder
    private var tmdbReviewsSection: some View {
        if (!hasLoadedReviews || isLoadingReviews) && tmdbReviews.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel("RECENSIONER FRÅN TMDB")
                ProgressView()
                    .tint(DetailPalette.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
            }
            .padding(.horizontal, 20)
        } else if hasLoadedReviews || reviewsError != nil {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    sectionLabel("RECENSIONER FRÅN TMDB")
                    Spacer()
                    Text("\(tmdbReviews.count) hämtade")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DetailPalette.mutedText)
                }

                if tmdbReviews.isEmpty && reviewsError == nil {
                    Text("Det finns inga publicerade recensioner för den här titeln ännu.")
                        .font(.system(size: 12))
                        .foregroundStyle(DetailPalette.secondaryText)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 14))
                }

                if !tmdbReviews.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(tmdbReviews) { review in
                                reviewCard(review).frame(width: 300)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                if let reviewsError {
                    Text(reviewsError)
                        .font(.system(size: 11))
                        .foregroundStyle(DetailPalette.secondaryText)
                    Button("Försök igen") {
                        Task {
                            if failedReviewPage != nil {
                                await loadMoreReviews()
                            } else {
                                await loadReviews()
                            }
                        }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DetailPalette.accent)
                } else if reviewPage < totalReviewPages {
                    Button {
                        Task { await loadMoreReviews() }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoadingReviews {
                                ProgressView().tint(DetailPalette.accent)
                            }
                            Text("Visa fler recensioner")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(DetailPalette.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoadingReviews)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func reviewCard(_ review: TMDBReview) -> some View {
        let isExpanded = expandedReviewIDs.contains(review.id)
        return VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .center, spacing: 9) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 25))
                    .foregroundStyle(DetailPalette.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(review.author.isEmpty ? "TMDB-användare" : review.author)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(DetailPalette.primaryText)
                        .lineLimit(1)
                    Text(String(review.createdAt.prefix(10)))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(DetailPalette.mutedText)
                }
                Spacer(minLength: 4)
                if let rating = review.authorDetails.rating {
                    Label(String(format: "%.1f", rating), systemImage: "star.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(DetailPalette.background)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(DetailPalette.accent, in: Capsule())
                }
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "quote.opening")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(DetailPalette.accent.opacity(0.8))
                Text(review.content)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(DetailPalette.secondaryText)
                    .lineSpacing(5)
                    .lineLimit(isExpanded ? nil : 6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button {
                    if isExpanded {
                        expandedReviewIDs.remove(review.id)
                    } else {
                        expandedReviewIDs.insert(review.id)
                    }
                } label: {
                    Label(isExpanded ? "Visa mindre" : "Läs hela recensionen", systemImage: isExpanded ? "chevron.up" : "arrow.up.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(DetailPalette.accent)
                }
                Spacer()
                if let url = review.url {
                    Link("Original hos TMDB", destination: url)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(DetailPalette.mutedText)
                }
            }
        }
        .padding(17)
        .background(
            LinearGradient(colors: [Color(hex: 0x263D56), DetailPalette.surface], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(DetailPalette.hairline, lineWidth: 1))
    }

    @MainActor
    private func loadReviews() async {
        guard !isLoadingReviews, (!hasLoadedReviews || reviewsError != nil) else { return }
        guard TMDBConfiguration.isConfigured else {
            reviewsError = "Lägg till din TMDB-token för att läsa recensioner."
            hasLoadedReviews = true
            return
        }
        let loadStart = ProcessInfo.processInfo.systemUptime
        isLoadingReviews = true
        reviewsError = nil
        defer { isLoadingReviews = false }
        do {
            let page = try await TMDBConfiguration.makeClient().reviews(for: item)
            guard !Task.isCancelled else { return }
            tmdbReviews = uniqueReviews(page.results)
            hasLoadedReviews = true
            reviewPage = page.page
            totalReviewPages = page.totalPages
            WatchlistPerformanceLog.measure("detail.reviews.ready count=\(tmdbReviews.count) pages=\(page.totalPages)", since: loadStart)
        } catch {
            guard !Task.isCancelled else { return }
            reviewsError = "Recensionerna kunde inte hämtas just nu."
            hasLoadedReviews = true
            WatchlistPerformanceLog.measure("detail.reviews.failed", since: loadStart)
        }
    }

    @MainActor
    private func uniqueReviews(_ reviews: [TMDBReview]) -> [TMDBReview] {
        var seenIDs = Set<String>()
        return reviews.filter { seenIDs.insert($0.id).inserted }
    }

    private func loadMoreReviews() async {
        let requestedPage = failedReviewPage ?? (reviewPage + 1)
        guard !isLoadingReviews, requestedPage <= totalReviewPages else { return }
        isLoadingReviews = true
        reviewsError = nil
        defer { isLoadingReviews = false }
        do {
            let page = try await TMDBConfiguration.makeClient().reviews(for: item, page: requestedPage)
            guard !Task.isCancelled else { return }
            // Deduplicate against both previously loaded pages and duplicates
            // that may occur inside this response page itself.
            var seenReviewIDs = Set(tmdbReviews.map(\.id))
            let newReviews = page.results.filter { seenReviewIDs.insert($0.id).inserted }
            tmdbReviews.append(contentsOf: newReviews)
            reviewPage = page.page
            totalReviewPages = page.totalPages
            failedReviewPage = nil
        } catch {
            guard !Task.isCancelled else { return }
            failedReviewPage = requestedPage
            reviewsError = "Fler recensioner kunde inte hämtas. Försök igen."
        }
    }

    @ViewBuilder
    private var castSection: some View {
        if !hasLoadedCredits || isLoadingCredits || !castMembers.isEmpty || creditsError != nil {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    sectionLabel("ROLLISTA")
                    Spacer()
                    if !castMembers.isEmpty {
                        Text("\(castMembers.count) personer")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(DetailPalette.mutedText)
                    }
                }

                if (!hasLoadedCredits || isLoadingCredits) && castMembers.isEmpty {
                    ProgressView().tint(DetailPalette.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                } else if !castMembers.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 13) {
                            ForEach(castMembers) { member in
                                castMemberCard(member)
                            }
                        }
                    }
                } else if let creditsError {
                    Text(creditsError)
                        .font(.system(size: 11))
                        .foregroundStyle(DetailPalette.secondaryText)
                    Button("Försök igen") {
                        Task { await loadCredits() }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DetailPalette.accent)
                } else {
                    Text("Ingen rollista finns tillgänglig för den här titeln.")
                        .font(.system(size: 11))
                        .foregroundStyle(DetailPalette.secondaryText)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private var productionCreditsSection: some View {
        Group {
            if isLoadingCredits && productionCrew.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    sectionLabel("BAKOM KAMERAN")
                    ProgressView()
                        .tint(DetailPalette.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
                .padding(.horizontal, 20)
            } else if !productionCrew.isEmpty {
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        sectionLabel("BAKOM KAMERAN")
                        Spacer()
                        Text("\(productionCrew.count) personer")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(DetailPalette.mutedText)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 13) {
                            ForEach(productionCrew, id: \.identity) { member in
                                castMemberCard(member.asCastMember)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
            } else if let creditsError {
                VStack(alignment: .leading, spacing: 8) {
                    sectionLabel("BAKOM KAMERAN")
                    Text(creditsError)
                        .font(.system(size: 11))
                        .foregroundStyle(DetailPalette.secondaryText)
                    Button("Försök igen") {
                        Task { await loadCredits() }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DetailPalette.accent)
                }
                .padding(.horizontal, 20)
            } else if hasLoadedCredits {
                VStack(alignment: .leading, spacing: 8) {
                    sectionLabel("BAKOM KAMERAN")
                    Text("Ingen produktionsinformation finns tillgänglig för den här titeln.")
                        .font(.system(size: 11))
                        .foregroundStyle(DetailPalette.secondaryText)
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private func castMemberCard(_ member: TMDBCastMember) -> some View {
        Button {
            selectedCastMember = member
        } label: {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let url = member.profileURL {
                    LazyImage(url: url) { state in
                        if let image = state.image {
                            image.resizable().scaledToFill()
                        } else if state.error != nil {
                            artworkLoadFailurePlaceholder
                        } else {
                            castPortraitPlaceholder
                        }
                    }
                    .processors([ImageProcessors.Resize(size: CGSize(width: 276, height: 336), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
                } else {
                    castPortraitPlaceholder
                }
            }
            .frame(width: 92, height: 112)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(member.name)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(DetailPalette.primaryText)
                .lineLimit(2)
                .frame(width: 92, alignment: .leading)
            Text(member.character.isEmpty ? "Roll ej angiven" : member.character)
                .font(.system(size: 9))
                .foregroundStyle(DetailPalette.secondaryText)
                .lineLimit(2)
                .frame(width: 92, alignment: .leading)
        }
        .frame(width: 92, alignment: .leading)
        .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Visa personens profil och filmografi")
    }

    private var castPortraitPlaceholder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(DetailPalette.surfaceElevated)
            .overlay {
                Image(systemName: "person.crop.rectangle")
                    .font(.system(size: 25, weight: .light))
                    .foregroundStyle(DetailPalette.mutedText)
            }
    }

    @MainActor
    private func loadCredits() async {
        guard !isLoadingCredits, (!hasLoadedCredits || creditsError != nil) else { return }
        let loadStart = ProcessInfo.processInfo.systemUptime
        isLoadingCredits = true
        creditsError = nil
        defer { isLoadingCredits = false }
        do {
            let result = try await TMDBConfiguration.makeClient().credits(for: item)
            guard !Task.isCancelled else { return }
            castMembers = result.cast.sorted { $0.order < $1.order }.prefix(20).map { $0 }
            let preferredJobs = ["Director", "Writer", "Screenplay", "Story", "Creator", "Executive Producer"]
            let preferredJobRanks = Dictionary(
                uniqueKeysWithValues: preferredJobs.enumerated().map { ($0.element, $0.offset) }
            )
            productionCrew = result.crew
                .filter { preferredJobRanks[$0.job] != nil }
                .sorted { lhs, rhs in
                    let leftRank = preferredJobRanks[lhs.job] ?? preferredJobs.count
                    let rightRank = preferredJobRanks[rhs.job] ?? preferredJobs.count
                    if leftRank != rightRank { return leftRank < rightRank }
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                }
                .reduce(into: [TMDBCrewMember]()) { result, member in
                    if !result.contains(where: { $0.identity == member.identity }) { result.append(member) }
                }
                .prefix(16).map { $0 }
            hasLoadedCredits = true
            WatchlistPerformanceLog.measure("detail.credits.ready cast=\(castMembers.count) crew=\(productionCrew.count)", since: loadStart)
        } catch {
            guard !Task.isCancelled else { return }
            creditsError = "Rollistan kunde inte hämtas just nu."
            hasLoadedCredits = true
            WatchlistPerformanceLog.measure("detail.credits.failed", since: loadStart)
        }
    }

    @ViewBuilder
    private var similarTitlesSection: some View {
        if !hasLoadedSimilar || isLoadingSimilar || !similarItems.isEmpty || similarError != nil {
            VStack(alignment: .leading, spacing: 13) {
                sectionLabel("DU KANSKE OCKSÅ GILLAR")
                if (!hasLoadedSimilar || isLoadingSimilar) && similarItems.isEmpty {
                    ProgressView()
                        .tint(DetailPalette.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                } else if !similarItems.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(similarItems.prefix(10)) { recommendation in
                                NavigationLink(value: recommendation) {
                                    SimilarTitleTile(item: recommendation)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .padding(.horizontal, -20)
                } else if let similarError {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(similarError)
                            .font(.system(size: 11))
                            .foregroundStyle(DetailPalette.secondaryText)
                        Button("Försök igen") {
                            Task { await loadSimilarTitles() }
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DetailPalette.accent)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 14))
                } else {
                    Text("Vi hittade inga liknande titlar just nu.")
                        .font(.system(size: 12))
                        .foregroundStyle(DetailPalette.secondaryText)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(.horizontal, 20)
        }
    }

    @MainActor
    private func loadSimilarTitles() async {
        guard !isLoadingSimilar, (!hasLoadedSimilar || similarError != nil) else { return }
        guard TMDBConfiguration.isConfigured else {
            similarError = "Lägg till din TMDB-token för att visa liknande titlar."
            hasLoadedSimilar = true
            return
        }
        let loadStart = ProcessInfo.processInfo.systemUptime
        isLoadingSimilar = true
        similarError = nil
        defer { isLoadingSimilar = false }
        do {
            let results = try await TMDBConfiguration.makeClient().similarTitles(to: item)
            guard !Task.isCancelled else { return }
            // Compare by TMDB identity rather than persisted stableID alone.
            // Legacy TV entries may still use the historical "tv-<id>" key.
            let savedMediaIDs = Set(libraryEntries.map { entry in
                let normalizedKind = MediaKind.isTelevisionStorageValue(entry.mediaKind) ? MediaKind.television.rawValue : entry.mediaKind
                return "\(normalizedKind)-\(entry.tmdbID)"
            })
            similarItems = results.filter {
                $0.id > 0
                    && $0.id != item.id
                    && $0.isAllowedForDiscovery
                    && !savedMediaIDs.contains($0.stableID)
            }
            hasLoadedSimilar = true
            WatchlistPerformanceLog.measure("detail.similar.ready count=\(similarItems.count)", since: loadStart)
        } catch {
            guard !Task.isCancelled else { return }
            similarError = "Liknande titlar kunde inte hämtas just nu."
            hasLoadedSimilar = true
            WatchlistPerformanceLog.measure("detail.similar.failed", since: loadStart)
        }
    }

    private var libraryEntry: LibraryEntry? {
        // The query already scopes entries to this TMDB identity. Older Seenr
        // imports can still carry the legacy "tv-<id>" stable ID, so comparing
        // only against the modern "television-<id>" ID loses the saved record.
        libraryEntries.first {
            $0.tmdbID == item.id
                && (item.kind == .movie
                    ? $0.mediaKind == "movie"
                    : MediaKind.isTelevisionStorageValue($0.mediaKind))
        }
    }

    private var libraryActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                isStatusPickerPresented = true
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: libraryEntry?.status.symbol ?? "plus")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(libraryEntry?.status.title.uppercased() ?? "VÄLJ STATUS")
                            .font(.system(size: 11, weight: .heavy))
                            .tracking(1.1)
                        Text(libraryEntry == nil ? "LÄGG TILL I MITT BIBLIOTEK" : "I MITT BIBLIOTEK · ÄNDRA STATUS")
                            .font(.system(size: 8, weight: .bold))
                            .tracking(0.9)
                            .opacity(0.78)
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(DetailPalette.background)
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .background(
                    LinearGradient(
                        colors: libraryEntry.map { statusColors(for: $0.status) } ?? [DetailPalette.accent, Color(hex: 0x7696B6)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                )
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(.white.opacity(0.20), lineWidth: 1))
            }
            .buttonStyle(.plain)
            favoriteButton(isFavorite: libraryEntry?.isFavorite ?? false)
            if item.kind == .television, libraryEntry != nil {
                Button {
                    setReturnWatchEnabled(!isReturnWatchEnabled)
                    synchronizeNotificationsAfterLibraryChange()
                } label: {
                    Label(isReturnWatchEnabled ? "Bevakar seriens återkomst" : "Bevaka nästa säsong", systemImage: isReturnWatchEnabled ? "bell.badge.fill" : "bell.badge")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DetailPalette.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .confirmationDialog(
            "Ta bort från biblioteket?",
            isPresented: Binding(
                get: { pendingLibraryRemoval != nil },
                set: { if !$0 { pendingLibraryRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Ta bort titel", role: .destructive) {
                guard let entry = pendingLibraryRemoval else { return }
                pendingLibraryRemoval = nil
                removeFromLibrary(entry)
            }
            Button("Avbryt", role: .cancel) {
                pendingLibraryRemoval = nil
            }
        } message: {
            Text("Titeln tas bort från ditt bibliotek. Registrerade visningstillfällen och avsnittsprogress påverkas inte.")
        }
    }

    private var statusPickerSheet: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(DetailPalette.primaryText)
                    Text("Välj status i ditt bibliotek")
                        .font(.system(size: 11))
                        .foregroundStyle(DetailPalette.mutedText)
                }
                Spacer()
                Button { isStatusPickerPresented = false } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(DetailPalette.secondaryText)
                        .frame(width: 30, height: 30)
                        .background(DetailPalette.surfaceElevated, in: Circle())
                }
                .buttonStyle(.plain)
            }
            ForEach(LibraryStatus.allCases) { status in
                Button {
                    if let entry = libraryEntry {
                        setLibraryStatus(status, for: entry)
                    } else {
                        addToLibrary(status: status)
                    }
                    isStatusPickerPresented = false
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: status.symbol)
                            .font(.system(size: 15, weight: .semibold))
                             .foregroundStyle(statusColors(for: status).first ?? DetailPalette.accent)
                            .frame(width: 25)
                        Text(status.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DetailPalette.primaryText)
                        Spacer()
                        if status == libraryEntry?.status {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(DetailPalette.accent)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                     .background(
                        LinearGradient(
                            colors: status == libraryEntry?.status
                                ? statusColors(for: status).map { $0.opacity(0.20) }
                                : [DetailPalette.surface, DetailPalette.surfaceElevated],
                            startPoint: .leading, endPoint: .trailing
                        ),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(status == libraryEntry?.status ? (statusColors(for: status).first ?? DetailPalette.accent).opacity(0.65) : DetailPalette.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            if libraryEntry != nil {
                Button(role: .destructive) {
                    pendingLibraryRemoval = libraryEntry
                    isStatusPickerPresented = false
                } label: {
                    Label("Ta bort från biblioteket", systemImage: "trash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.red.opacity(0.9))
                        .padding(.top, 3)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DetailPalette.background.ignoresSafeArea())
    }

    private func statusColors(for status: LibraryStatus) -> [Color] {
        switch status {
        case .wantToWatch: [Color(hex: 0x8FA9C5), Color(hex: 0x607F9F)]
        case .monitoring: [Color(hex: 0xD6B15E), Color(hex: 0xA98235)]
        case .watching: [Color(hex: 0x58B7A0), Color(hex: 0x287F73)]
        case .watched: [Color(hex: 0x79B96A), Color(hex: 0x4D874B)]
        case .onHold: [Color(hex: 0xD99A57), Color(hex: 0xA66B35)]
        case .dropped: [Color(hex: 0xD46E75), Color(hex: 0x963E4B)]
        }
    }

    private var isReturnWatchEnabled: Bool {
        Set(returnWatchIDsRaw.split(separator: ",").compactMap { Int($0) }).contains(item.id)
    }

    private func setReturnWatchEnabled(_ enabled: Bool) {
        var ids = Set(returnWatchIDsRaw.split(separator: ",").compactMap { Int($0) })
        if enabled { ids.insert(item.id) } else { ids.remove(item.id) }
        returnWatchIDsRaw = ids.sorted().map(String.init).joined(separator: ",")
    }

    private func setLibraryStatus(_ status: LibraryStatus, for entry: LibraryEntry) {
        let previousStatus = entry.statusRawValue
        let previousUpdatedAt = entry.dateUpdated
        let previousReturnWatchIDs = returnWatchIDsRaw
        entry.status = status
        if item.kind == .television {
            setReturnWatchEnabled(status == .watched)
        }
        do {
            try modelContext.save()
            persistenceError = nil
            synchronizeNotificationsAfterLibraryChange()
        } catch {
            let saveError = error.localizedDescription
            entry.statusRawValue = previousStatus
            entry.dateUpdated = previousUpdatedAt
            returnWatchIDsRaw = previousReturnWatchIDs
            persistenceError = saveError
        }
    }

    private func synchronizeNotificationsAfterLibraryChange() {
        Task { @MainActor in
            do {
                _ = try await WatchlistNotificationService.synchronize(in: modelContext, force: true)
            } catch {
                // A failed refresh is retried on the next app activation.
            }
        }
    }

    private func addToLibrary(status: LibraryStatus) {
        let entry = LibraryEntry(item: item, status: status)
        if item.kind == .television && !televisionSeasons.isEmpty {
            entry.episodeTotalCount = televisionSeasons.reduce(0) { $0 + $1.episodeCount }
            entry.nextEpisodeTitle = nextEpisodeToAir?.name
            entry.nextEpisodeCode = nextEpisodeToAir?.displayCode
            entry.nextEpisodeAirDate = nextEpisodeToAir?.airDate
        }
        let previousReturnWatchIDs = returnWatchIDsRaw
        if item.kind == .television && status == .watched { setReturnWatchEnabled(true) }
        modelContext.insert(entry)
        do {
            try modelContext.save()
            persistenceError = nil
            synchronizeNotificationsAfterLibraryChange()
        } catch {
            let saveError = error.localizedDescription
            returnWatchIDsRaw = previousReturnWatchIDs
            modelContext.delete(entry)
            persistenceError = saveError
        }
    }

    private func removeFromLibrary(_ entry: LibraryEntry) {
        let previousReturnWatchIDs = returnWatchIDsRaw
        if item.kind == .television { setReturnWatchEnabled(false) }
        modelContext.delete(entry)
        do {
            try modelContext.save()
            persistenceError = nil
            synchronizeNotificationsAfterLibraryChange()
        } catch {
            let saveError = error.localizedDescription
            returnWatchIDsRaw = previousReturnWatchIDs
            modelContext.insert(entry)
            persistenceError = saveError
        }
    }

    @ViewBuilder
    private var movieHistorySection: some View {
        if item.kind == .movie {
            let viewingEvents = movieWatchEvents
                .filter { $0.tmdbID == item.id }
                .sorted { $0.watchedAt > $1.watchedAt }
            let viewingCount = viewingEvents.count

            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("TITTARHISTORIK")
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(viewingCount == 0 ? "Har du sett filmen?" : "Sedd \(viewingCount) gånger")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DetailPalette.primaryText)
                        if !viewingEvents.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(Array(viewingEvents.prefix(3).enumerated()), id: \.offset) { index, event in
                                    HStack(spacing: 5) {
                                        Image(systemName: index == 0 ? "clock.fill" : "arrow.uturn.backward")
                                            .font(.system(size: 8, weight: .semibold))
                                        Text(index == 0 ? "Senast" : "Tidigare")
                                            .font(.system(size: 9, weight: .medium))
                                        Text(event.watchedAt.formatted(.dateTime.locale(Locale(identifier: "sv_SE")).day().month(.abbreviated).year()))
                                            .font(.system(size: 9, weight: .medium))
                                    }
                                    .foregroundStyle(index == 0 ? DetailPalette.accent : DetailPalette.mutedText)
                                }
                            }
                        } else {
                            Text("Ingen visning registrerad ännu.")
                                .font(.system(size: 10))
                                .foregroundStyle(DetailPalette.secondaryText)
                        }
                        Text("Varje registrering sparas separat, även omtittningar.")
                            .font(.system(size: 10))
                            .foregroundStyle(DetailPalette.secondaryText)
                    }
                    Spacer(minLength: 4)
                    Button {
                        registerMovieViewing()
                    } label: {
                        Label(viewingCount == 0 ? "Registrera" : "Omtittning", systemImage: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(DetailPalette.background)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 10)
                            .background(DetailPalette.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(14)
                .background(
                    LinearGradient(
                        colors: [DetailPalette.surfaceElevated, DetailPalette.surface],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(DetailPalette.hairline, lineWidth: 1))
            }
            .padding(.horizontal, 20)
        }
    }

    private func registerMovieViewing() {
        let existingEntry = libraryEntry
        let previousStatus = existingEntry?.statusRawValue
        let previousUpdatedAt = existingEntry?.dateUpdated
        let entry = existingEntry ?? LibraryEntry(item: item, status: .watched)
        let event = MovieWatchEvent(
            tmdbID: item.id,
            title: item.title,
            posterPath: item.posterPath
        )

        modelContext.insert(event)
        if existingEntry == nil {
            modelContext.insert(entry)
        }
        entry.status = .watched

        do {
            try modelContext.save()
            persistenceError = nil
            synchronizeNotificationsAfterLibraryChange()
        } catch {
            let saveError = error.localizedDescription
            modelContext.delete(event)

            if let previousStatus, let previousUpdatedAt {
                entry.statusRawValue = previousStatus
                entry.dateUpdated = previousUpdatedAt
            } else {
                modelContext.delete(entry)
            }

            persistenceError = saveError
        }
    }

    private func favoriteButton(isFavorite: Bool) -> some View {
        Button {
            let existingEntry = libraryEntry
            let previousFavorite = existingEntry?.isFavorite
            let previousUpdatedAt = existingEntry?.dateUpdated
            let entry = existingEntry ?? LibraryEntry(item: item)
            if existingEntry == nil {
                if item.kind == .television && !televisionSeasons.isEmpty {
                    entry.episodeTotalCount = televisionSeasons.reduce(0) { $0 + $1.episodeCount }
                    entry.nextEpisodeTitle = nextEpisodeToAir?.name
                    entry.nextEpisodeCode = nextEpisodeToAir?.displayCode
                    entry.nextEpisodeAirDate = nextEpisodeToAir?.airDate
                }
                entry.isFavorite = true
                modelContext.insert(entry)
            } else {
                entry.isFavorite.toggle()
                entry.dateUpdated = .now
            }

            do {
                try modelContext.save()
                persistenceError = nil
            } catch {
                let saveError = error.localizedDescription
                if let previousFavorite, let previousUpdatedAt {
                    entry.isFavorite = previousFavorite
                    entry.dateUpdated = previousUpdatedAt
                } else {
                    modelContext.delete(entry)
                }
                persistenceError = saveError
            }
        } label: {
            Label(
                isFavorite ? "Ta bort från favoriter" : "Lägg till i favoriter",
                systemImage: isFavorite ? "heart.fill" : "heart"
            )
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isFavorite ? DetailPalette.accent : DetailPalette.secondaryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(DetailPalette.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var addToCustomListSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            sectionLabel("EGNA SAMLINGAR")
            if customLists.isEmpty {
                NavigationLink {
                    CustomListsView()
                } label: {
                    Label("Skapa en lista", systemImage: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DetailPalette.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 12))
                }
            } else {
                ForEach(customLists) { list in
                    let isSaved = customListItems.contains {
                        $0.listID == list.id &&
                        $0.tmdbID == item.id &&
                        (($0.mediaKind == "movie") == (item.kind == .movie))
                    }
                    Button {
                        if isSaved {
                            remove(item, from: list)
                        } else {
                            add(item, to: list)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isSaved ? "checkmark.circle.fill" : "plus.circle")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(isSaved ? DetailPalette.accent : DetailPalette.secondaryText)
                            Text(list.name)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DetailPalette.primaryText)
                            Spacer()
                            Text(isSaved ? "TILLAGD" : "LÄGG TILL")
                                .font(.system(size: 8, weight: .heavy))
                                .tracking(0.9)
                                .foregroundStyle(isSaved ? DetailPalette.accent : DetailPalette.mutedText)
                        }
                        .padding(13)
                        .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(isSaved ? DetailPalette.accent.opacity(0.35) : DetailPalette.hairline, lineWidth: 1))
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isSaved ? "Ta bort från \(list.name)" : "Lägg till i \(list.name)")
                }
            }
        }
        .padding(.horizontal, 20)
    }

    private func add(_ mediaItem: MediaItem, to list: CustomList) {
        let stableID = "\(list.id)::\(mediaItem.stableID)"
        guard !customListItems.contains(where: { $0.stableID == stableID }) else { return }

        let membership = CustomListItem(listID: list.id, item: mediaItem)
        let previousUpdatedAt = list.updatedAt
        modelContext.insert(membership)
        list.updatedAt = .now

        do {
            try modelContext.save()
            persistenceError = nil
        } catch {
            let saveError = error.localizedDescription
            modelContext.delete(membership)
            list.updatedAt = previousUpdatedAt
            persistenceError = saveError
        }
    }

    private func remove(_ mediaItem: MediaItem, from list: CustomList) {
        guard let membership = customListItems.first(where: {
            $0.listID == list.id && $0.tmdbID == mediaItem.id &&
            (($0.mediaKind == "movie") == (mediaItem.kind == .movie))
        }) else { return }
        let previousUpdatedAt = list.updatedAt
        modelContext.delete(membership)
        list.updatedAt = .now
        do {
            try modelContext.save()
            persistenceError = nil
        } catch {
            let saveError = error.localizedDescription
            modelContext.insert(membership)
            list.updatedAt = previousUpdatedAt
            persistenceError = saveError
        }
    }

    private var metadata: some View {
        HStack(spacing: 10) {
            if let year = item.releaseDate?.prefix(4), !year.isEmpty {
                metadataText(String(year))
            }
            if item.voteAverage > 0 {
                metadataText("★  " + String(format: "%.1f", item.voteAverage))
            }
        }
        .padding(.horizontal, 20)
    }


    @ViewBuilder
    private var upNextSection: some View {
        if item.kind == .television,
           let lastEpisode = lastEpisodeToAir,
           let nextEpisode = nextEpisodeToAir,
           let nextDate = premiereDate(from: nextEpisode.airDate),
           nextDate >= Calendar.current.startOfDay(for: .now),
           episodeProgressEntries.contains(where: {
               $0.seriesID == item.id &&
               $0.seasonNumber == lastEpisode.seasonNumber &&
               $0.episodeNumber == lastEpisode.episodeNumber &&
               $0.isWatched
           }) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "forward.end.fill")
                        .foregroundStyle(DetailPalette.accent)
                    sectionLabel("UP NEXT")
                    Spacer()
                    Text("NÄSTA AVSNITT")
                        .font(.system(size: 8, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(DetailPalette.mutedText)
                }

                HStack(spacing: 13) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(DetailPalette.accent.opacity(0.12))
                            .frame(width: 54, height: 62)
                        Image(systemName: "tv")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(DetailPalette.accent)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(nextEpisode.displayCode)
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1)
                            .foregroundStyle(DetailPalette.accent)
                        Text(nextEpisode.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DetailPalette.primaryText)
                            .lineLimit(2)
                        Text("Släpps " + nextDate.formatted(.dateTime.locale(Locale(identifier: "sv_SE")).weekday(.wide).day().month(.wide)).capitalized)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DetailPalette.secondaryText)
                    }
                    Spacer(minLength: 0)
                }
                .padding(13)
                .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(DetailPalette.hairline, lineWidth: 1))

                Text("Du har markerat det senast släppta avsnittet som sett.")
                    .font(.system(size: 10))
                    .foregroundStyle(DetailPalette.mutedText)
            }
            .padding(.horizontal, 20)
        }
    }

    private func premiereDate(from value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: value)
    }

    @ViewBuilder
    private var importedWorkRatingsSection: some View {
        let ratings = importedWorkRatings
            .filter { $0.seriesID == item.id && ["season", "episode"].contains($0.kind) }
            .sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }

        Group {
            if item.kind == .television && !ratings.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    sectionLabel("IMPORTEDERA SÄSONGS- OCH AVSNITTSBETYG")
                    ForEach(ratings, id: \.stableID) { rating in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(rating.kind == "season"
                                     ? "Säsong \(rating.seasonNumber ?? 0)"
                                     : "S\(String(format: "%02d", rating.seasonNumber ?? 0))E\(String(format: "%02d", rating.episodeNumber ?? 0)) · \(rating.title)")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(DetailPalette.primaryText)
                                Spacer()
                                Text(String(format: "%.1f/10", rating.score))
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(DetailPalette.accent)
                            }
                            if let review = rating.review, !review.isEmpty {
                                Text(review)
                                    .font(.system(size: 11))
                                    .foregroundStyle(DetailPalette.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if rating.isSpoiler {
                                Label("Innehåller spoilers", systemImage: "eye.slash")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(DetailPalette.mutedText)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    @ViewBuilder
    private func televisionSeasonsSection(watchedEpisodeIDs: Set<String>, watchedCountsBySeason: [Int: Int]) -> some View {
        if item.kind == .television {
            VStack(alignment: .leading, spacing: 16) {
                sectionLabel("SÄSONGER")
                if isLoadingSeasons && televisionSeasons.isEmpty {
                    ProgressView("Hämtar säsonger…")
                        .tint(DetailPalette.accent)
                } else if let seasonError {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(seasonError)
                            .font(.system(size: 12))
                            .foregroundStyle(DetailPalette.secondaryText)
                        Button {
                            Task { await loadTelevisionSeasons() }
                        } label: {
                            Label("Försök hämta säsonger igen", systemImage: "arrow.clockwise")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DetailPalette.accent)
                        }
                        .disabled(isLoadingSeasons)
                    }
                } else if televisionSeasons.isEmpty {
                    Text("Ingen säsongsinformation finns tillgänglig.")
                        .font(.system(size: 12))
                        .foregroundStyle(DetailPalette.secondaryText)
                } else {
                    seriesProgressShowcase(
                        watchedCount: watchedEpisodeIDs.count,
                        watchedCountsBySeason: watchedCountsBySeason
                    )

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(televisionSeasons) { season in
                                seasonRow(
                                    season,
                                    watchedEpisodeIDs: watchedEpisodeIDs,
                                    watchedCount: watchedCountsBySeason[season.seasonNumber, default: 0]
                                )
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    if let selectedSeason = televisionSeasons.first(where: { $0.seasonNumber == expandedSeason }) {
                        expandedSeasonContent(
                            selectedSeason,
                            watchedEpisodeIDs: watchedEpisodeIDs,
                            watchedCount: watchedCountsBySeason[selectedSeason.seasonNumber, default: 0]
                        )
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
            .padding(.horizontal, 20)
        } else {
            EmptyView()
        }
    }

    private func seriesProgressShowcase(
        watchedCount: Int,
        watchedCountsBySeason: [Int: Int]
    ) -> some View {
        let totalEpisodes = televisionSeasons.reduce(0) { $0 + $1.episodeCount }
        let remaining = max(0, totalEpisodes - watchedCount)
        let fraction = totalEpisodes > 0 ? min(1, Double(watchedCount) / Double(totalEpisodes)) : 0
        let latestSeason = televisionSeasons.last
        let latestWatched = episodeProgressEntries
            .filter { $0.isWatched && $0.seriesID == item.id }
            .sorted { ($0.watchedAt ?? .distantPast) > ($1.watchedAt ?? .distantPast) }
            .first

        return VStack(alignment: .leading, spacing: 0) {
            Text("DIN PROGRESS")
                .font(.system(size: 10, weight: .heavy))
                .tracking(1.5)
                .foregroundStyle(DetailPalette.primaryText)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)

            ZStack(alignment: .topLeading) {
                if let url = item.backdropURL {
                    LazyImage(url: url) { state in
                        if let image = state.image {
                            image.resizable().scaledToFill()
                        } else {
                            DetailPalette.surface
                        }
                    }
                    // The progress backdrop is rendered at roughly 390×190 pt.
                    // Bound decoding to a 3× viewport instead of retaining the full source image.
                    .processors([ImageProcessors.Resize(size: CGSize(width: 1170, height: 570), contentMode: .aspectFill)])
                    .onDisappear(.lowerPriority)
                    .frame(height: 190)
                    .clipped()
                } else {
                    DetailPalette.surface.frame(height: 190)
                }
                LinearGradient(
                    colors: [.black.opacity(0.94), .black.opacity(0.68), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                VStack(alignment: .leading, spacing: 7) {
                    if let next = nextEpisodeToAir {
                        HStack(spacing: 6) {
                            Image(systemName: "star.fill")
                                .foregroundStyle(DetailPalette.accent)
                            Text("UP NEXT")
                                .foregroundStyle(DetailPalette.accent)
                            Text("· SÄSONG \(next.seasonNumber) · AVSNITT \(next.episodeNumber)")
                                .foregroundStyle(.white.opacity(0.78))
                        }
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(1)
                        Text(next.name.uppercased())
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if let airDate = next.airDate, !airDate.isEmpty {
                            Text("Nästa avsnitt · \(airDate)")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.78))
                        }
                    } else {
                        Text("DIN SERIE")
                            .font(.system(size: 10, weight: .heavy))
                            .tracking(1.2)
                            .foregroundStyle(DetailPalette.accent)
                        Text(item.title)
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                    }
                }
                .padding(18)
            }
            .frame(height: 190)
            .clipped()

            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("ALLA AVSNITT")
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(1.1)
                        .foregroundStyle(DetailPalette.secondaryText)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(watchedCount)")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(DetailPalette.primaryText)
                        Text("/\(totalEpisodes)")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(DetailPalette.secondaryText)
                    }
                    Text("\(Int(fraction * 100))% · \(remaining) kvar")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DetailPalette.secondaryText)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(DetailPalette.surfaceElevated)
                            Capsule().fill(DetailPalette.accent)
                                .frame(width: proxy.size.width * fraction)
                        }
                    }
                    .frame(height: 7)
                }

                Divider().overlay(DetailPalette.hairline)
                VStack(alignment: .leading, spacing: 10) {
                    Text("SÄSONGER")
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(1.1)
                        .foregroundStyle(DetailPalette.secondaryText)
                    ForEach(televisionSeasons) { season in
                        let count = watchedCountsBySeason[season.seasonNumber, default: 0]
                        let seasonTotal = max(0, season.episodeCount)
                        HStack(spacing: 9) {
                            Text("Säsong \(season.seasonNumber)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(DetailPalette.primaryText)
                                .frame(width: 82, alignment: .leading)
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(DetailPalette.surfaceElevated)
                                    Capsule().fill(DetailPalette.accent)
                                        .frame(width: proxy.size.width * (seasonTotal > 0 ? min(1, Double(count) / Double(seasonTotal)) : 0))
                                }
                            }
                            .frame(height: 6)
                            Text("\(count)/\(seasonTotal)")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundStyle(DetailPalette.secondaryText)
                                .frame(width: 42, alignment: .trailing)
                        }
                    }
                }

                Divider().overlay(DetailPalette.hairline)
                VStack(alignment: .leading, spacing: 6) {
                    Text("HISTORIK")
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(1.1)
                        .foregroundStyle(DetailPalette.secondaryText)
                    if let latestWatched {
                        Text("Senast sett: S\(latestWatched.seasonNumber) · Avsnitt \(latestWatched.episodeNumber)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DetailPalette.primaryText)
                    } else {
                        Text("Inga avsnitt markerade som sedda ännu")
                            .font(.system(size: 12))
                            .foregroundStyle(DetailPalette.secondaryText)
                    }
                }

                Divider().overlay(DetailPalette.hairline)
                VStack(alignment: .leading, spacing: 5) {
                    Text("SENASTE SÄSONGEN")
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(1.1)
                        .foregroundStyle(DetailPalette.secondaryText)
                    if let latestSeason {
                        Text("Säsong \(latestSeason.seasonNumber)")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(DetailPalette.primaryText)
                        Text("\(latestSeason.episodeCount) avsnitt")
                            .font(.system(size: 11))
                            .foregroundStyle(DetailPalette.secondaryText)
                    } else {
                        Text("Ingen säsongsinformation")
                            .font(.system(size: 11))
                            .foregroundStyle(DetailPalette.secondaryText)
                    }
                }
            }
            .padding(16)
            .background(DetailPalette.surface)
        }
        .background(DetailPalette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(DetailPalette.hairline, lineWidth: 1))
    }

    private func seriesProgressSummary(watchedCount: Int) -> some View {
        let totalEpisodes = televisionSeasons.reduce(0) { $0 + $1.episodeCount }
        let watchedEpisodes = watchedCount
        let progress = totalEpisodes > 0
            ? min(1, Double(watchedEpisodes) / Double(totalEpisodes))
            : 0

        let remainingEpisodes = max(0, totalEpisodes - watchedEpisodes)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("ALLA AVSNITT")
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(1.3)
                    .foregroundStyle(DetailPalette.mutedText)
                Spacer()
                Text("\(Int(progress * 100))% KLART")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(DetailPalette.accent)
            }

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(watchedEpisodes)")
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .foregroundStyle(DetailPalette.primaryText)
                Text("/ \(totalEpisodes) sedda")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DetailPalette.secondaryText)
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(remainingEpisodes)")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(DetailPalette.primaryText)
                    Text("KVAR")
                        .font(.system(size: 8, weight: .heavy))
                        .tracking(1)
                        .foregroundStyle(DetailPalette.mutedText)
                }
            }

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(DetailPalette.surfaceElevated)
                    Capsule()
                        .fill(LinearGradient(
                            colors: [DetailPalette.accent.opacity(0.7), DetailPalette.accent],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                        .frame(width: geometry.size.width * CGFloat(progress))
                }
            }
            .frame(height: 7)
        }
        .padding(15)
        .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(DetailPalette.hairline, lineWidth: 1)
        }
    }

    private func seasonRow(
        _ season: TVSeason,
        watchedEpisodeIDs: Set<String>,
        watchedCount: Int
    ) -> some View {
        let isExpanded = expandedSeason == season.seasonNumber
        let posterURL = TMDBArtworkPath.url(for: season.posterPath, size: "w342")

        return Button {
            Task { await toggleSeason(season) }
        } label: {
            seasonPoster(url: posterURL)
                .frame(width: 142, height: 213)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .center, endPoint: .bottom)
                        .frame(height: 78)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    Text("SÄSONG \(season.seasonNumber)")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .tracking(1.25)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(Color(hex: 0x071426).opacity(0.97))
                                .overlay(Capsule().stroke(Color(hex: 0xF2B477), lineWidth: 1.4))
                        )
                        .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.6).padding(2))
                        .shadow(color: .black.opacity(0.92), radius: 10, y: 3)
                        .shadow(color: Color(hex: 0xF2A35A).opacity(0.28), radius: 5, y: 0)
                        .padding(.bottom, 12)
                }
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            Text("\(watchedCount)/\(season.episodeCount)")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                            Spacer(minLength: 0)
                            if season.episodeCount > 0 {
                                Text("\(Int((Double(watchedCount) / Double(season.episodeCount) * 100).rounded()))%")
                                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.82))
                            }
                        }
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.24))
                                Capsule()
                                    .fill(DetailPalette.accent)
                                    .frame(width: geometry.size.width * CGFloat(season.episodeCount > 0 ? min(1, Double(watchedCount) / Double(season.episodeCount)) : 0))
                            }
                        }
                        .frame(height: 4)
                    }
                    // Keep the percentage clear of the selected-state checkmark.
                    // The checkmark occupies the poster's upper trailing corner.
                    .padding(.trailing, isExpanded ? 28 : 0)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 9))
                    .padding(8)
                }
                .overlay(alignment: .topTrailing) {
                    if isExpanded {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(DetailPalette.accent, DetailPalette.background)
                            .padding(8)
                    }
                }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Visa säsong \(season.seasonNumber), \(season.episodeCount) avsnitt")
    }

    @ViewBuilder
    private func seasonPoster(url: URL?) -> some View {
        if let url {
            LazyImage(url: url) { state in
                if let image = state.image {
                    image.resizable().scaledToFill()
                } else {
                    seasonPosterPlaceholder
                }
            }
            .processors([ImageProcessors.Resize(size: CGSize(width: 396, height: 594), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
        } else {
            seasonPosterPlaceholder
        }
    }

    @ViewBuilder
    private func expandedSeasonContent(
        _ season: TVSeason,
        watchedEpisodeIDs: Set<String>,
        watchedCount: Int
    ) -> some View {
        if let episodes = episodesBySeason[season.seasonNumber] {
            HStack(spacing: 10) {
                Text("\(watchedCount) av \(episodes.count) sedda")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DetailPalette.secondaryText)
                Spacer()
                Menu {
                    Button {
                        setSeasonWatched(episodes, watched: true)
                    } label: {
                        Label("Markera hela säsongen som sedd", systemImage: "checkmark.circle")
                    }
                    Button(role: .destructive) {
                        setSeasonWatched(episodes, watched: false)
                    } label: {
                        Label("Återställ säsongen", systemImage: "arrow.counterclockwise")
                    }
                } label: {
                    Label("Säsongsåtgärder", systemImage: "ellipsis.circle")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DetailPalette.accent)
                }
                .disabled(episodes.contains { episode in
                    let stableID = EpisodeProgress.makeStableID(
                        seriesID: item.id,
                        seasonNumber: episode.seasonNumber,
                        episodeNumber: episode.episodeNumber
                    )
                    return pendingEpisodeWrites.contains(stableID)
                })
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 10)

            if let seasonRating = importedWorkRatings.first(where: {
                $0.seriesID == item.id && $0.kind == "season" && $0.seasonNumber == season.seasonNumber
            }) {
                HStack(spacing: 12) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(DetailPalette.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("DITT SÄSONGSBETYG")
                            .font(.system(size: 8, weight: .heavy))
                            .tracking(1.2)
                            .foregroundStyle(DetailPalette.secondaryText)
                        if let review = seasonRating.review, !review.isEmpty {
                            Text(review)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(DetailPalette.secondaryText)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 4)
                    Text(String(format: "%.1f", seasonRating.score))
                        .font(.system(size: 23, weight: .black, design: .rounded))
                        .foregroundStyle(DetailPalette.primaryText)
                    Text("/10")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(DetailPalette.mutedText)
                }
                .padding(13)
                .background(
                    LinearGradient(colors: [DetailPalette.accent.opacity(0.20), DetailPalette.surfaceElevated],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(DetailPalette.accent.opacity(0.35), lineWidth: 1))
                .padding(.bottom, 10)
            }

            LazyVStack(spacing: 0) {
                ForEach(episodes) { episode in
                    episodeRow(episode, watchedEpisodeIDs: watchedEpisodeIDs)
                    if episode.id != episodes.last?.id {
                        Rectangle().fill(DetailPalette.hairline).frame(height: 1)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
            .background(DetailPalette.surface, in: RoundedRectangle(cornerRadius: 13))
        } else if loadingSeasonNumber == season.seasonNumber {
            ProgressView("Hämtar avsnitt…")
                .tint(DetailPalette.accent)
                .font(.system(size: 11))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        } else if let error = seasonEpisodeErrors[season.seasonNumber] {
            VStack(alignment: .leading, spacing: 9) {
                Text("Kunde inte hämta avsnitten.\n\(error)")
                    .font(.system(size: 10))
                    .foregroundStyle(DetailPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    Task { await toggleSeason(season) }
                } label: {
                    Label("Försök igen", systemImage: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DetailPalette.accent)
                }
                .disabled(loadingSeasonNumber != nil)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
        }
    }

    private var seasonPosterPlaceholder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(DetailPalette.surfaceElevated)
            .overlay {
                Image(systemName: "tv")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(DetailPalette.mutedText)
            }
    }

    private func episodeStill(_ episode: TVEpisode) -> some View {
        Group {
            if let url = TMDBArtworkPath.url(for: episode.stillPath, size: "w300") {
                LazyImage(url: url) { state in
                    if let image = state.image { image.resizable().scaledToFill() }
                    else if state.error != nil { artworkLoadFailurePlaceholder }
                    else { episodeStillPlaceholder }
                }
                .processors([ImageProcessors.Resize(
                    size: CGSize(width: 312, height: 186),
                    contentMode: .aspectFill
                )])
            .onDisappear(.lowerPriority)
            } else {
                episodeStillPlaceholder
            }
        }
        .frame(width: 104, height: 62)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var episodeStillPlaceholder: some View {
        ZStack {
            DetailPalette.surfaceElevated
            Image(systemName: "play.rectangle")
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(DetailPalette.mutedText)
        }
    }

    private func episodeRow(_ episode: TVEpisode, watchedEpisodeIDs: Set<String>) -> some View {
        // Resolve the persisted watched state once per row render instead of
        // repeating the same linear SwiftData-array lookup for each control.
        let episodeStableID = EpisodeProgress.makeStableID(
            seriesID: item.id,
            seasonNumber: episode.seasonNumber,
            episodeNumber: episode.episodeNumber
        )
        let isWatched = optimisticWatchedStates[episodeStableID] ?? watchedEpisodeIDs.contains(episodeStableID)

        return HStack(alignment: .top, spacing: 11) {
            episodeStill(episode)

            VStack(alignment: .leading, spacing: 4) {
                Text(episode.displayCode)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(DetailPalette.accent)
                Text(episode.name.isEmpty ? "Avsnitt \(episode.episodeNumber)" : episode.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DetailPalette.primaryText)
                HStack(spacing: 8) {
                    if let airDate = episode.airDate, !airDate.isEmpty {
                        Text(airDate)
                    }
                    if let runtime = episode.runtime, runtime > 0 {
                        Text("\(runtime) min")
                    }
                }
                .font(.system(size: 9))
                .foregroundStyle(DetailPalette.mutedText)
                if !episode.overview.isEmpty {
                    Text(episode.overview)
                        .font(.system(size: 10))
                        .foregroundStyle(DetailPalette.secondaryText)
                        .lineLimit(3)
                }
            }
            Spacer(minLength: 0)

            Button {
                toggleEpisodeProgress(episode)
            } label: {
                Image(systemName: isWatched ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(isWatched ? Color(hex: 0x35C979) : DetailPalette.mutedText)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(pendingEpisodeWrites.contains(episodeStableID))
            .accessibilityLabel(isWatched ? "Markera som ej sedd" : "Markera som sedd")
            .contextMenu {
                if isWatched {
                    Button {
                        registerEpisodeRewatch(episode)
                    } label: {
                        Label("Registrera omtittning", systemImage: "arrow.clockwise")
                    }
                }
            }
        }
        .padding(.vertical, 10)
    }

    @MainActor
    private func setSeasonWatched(_ episodes: [TVEpisode], watched: Bool) {
        guard !episodes.isEmpty else { return }
        let requestedIDs = Set(episodes.map {
            EpisodeProgress.makeStableID(
                seriesID: item.id,
                seasonNumber: $0.seasonNumber,
                episodeNumber: $0.episodeNumber
            )
        })
        // A second bulk action must not race an in-flight write for the same
        // episodes; otherwise an older transaction could overwrite newer UI intent.
        guard requestedIDs.isDisjoint(with: pendingEpisodeWrites) else {
            WatchlistPerformanceLog.mark("season_bulk.skipped_pending series=\(item.id) episodes=\(episodes.count)")
            return
        }
        let bulkStart = ProcessInfo.processInfo.systemUptime
        WatchlistPerformanceLog.mark("season_bulk.begin series=\(item.id) season=\(episodes.first?.seasonNumber ?? -1) episodes=\(episodes.count) watched=\(watched)")

        // Capture previous row state and publish the target state immediately.
        // The database transaction runs on EpisodeProgressWriter, not this actor.
        var previousStates: [String: Bool] = [:]
        var stableIDs: [String] = []
        stableIDs.reserveCapacity(episodes.count)

        for episode in episodes {
            let id = EpisodeProgress.makeStableID(
                seriesID: item.id,
                seasonNumber: episode.seasonNumber,
                episodeNumber: episode.episodeNumber
            )
            stableIDs.append(id)
            previousStates[id] = optimisticWatchedStates[id]
                ?? watchedEpisodeIDs.contains(id)
            setOptimisticWatchedState(watched, for: episode)
            pendingEpisodeWrites.insert(id)
        }

        WatchlistPerformanceLog.measure("season_bulk.optimistic episodes=\(episodes.count)", since: bulkStart)
        Task { @MainActor in
            defer { stableIDs.forEach { pendingEpisodeWrites.remove($0) } }
            do {
                let writer = EpisodeProgressWriter(modelContainer: modelContext.container)
                let writeStart = ProcessInfo.processInfo.systemUptime
                try await writer.setSeasonWatched(watched, seriesID: item.id, episodes: episodes)
                WatchlistPerformanceLog.measure("season_bulk.background_save_success", since: writeStart)
                WatchlistPerformanceLog.measure("season_bulk.complete", since: bulkStart)
                persistenceError = nil

                if watched, item.kind == .television, let entry = libraryEntry {
                    Task { @MainActor in await updateReturnWatchIfCaughtUpAfterBulkMark(entry: entry) }
                }
            } catch {
                WatchlistPerformanceLog.measure("season_bulk.background_save_failed", since: bulkStart)
                for episode in episodes {
                    let id = EpisodeProgress.makeStableID(
                        seriesID: item.id,
                        seasonNumber: episode.seasonNumber,
                        episodeNumber: episode.episodeNumber
                    )
                    setOptimisticWatchedState(previousStates[id] ?? false, for: episode, keepOverride: false)
                }
                persistenceError = error.localizedDescription
            }
        }
    }

    @MainActor
    private func updateReturnWatchIfCaughtUpAfterBulkMark(entry: LibraryEntry) async {
        guard TMDBConfiguration.isConfigured else { return }
        do {
            let client = TMDBConfiguration.makeClient()
            let details = try await client.televisionDetails(id: entry.tmdbID)
            guard !Task.isCancelled else { return }
            // Season metadata is independent. Fetch in small concurrent batches:
            // this avoids serial round-trips without flooding TMDB for long-running shows.
            let seasons = details.regularSeasons.sorted { $0.seasonNumber < $1.seasonNumber }
            var seasonResponses: [TVSeasonDetails] = []
            for startIndex in stride(from: 0, to: seasons.count, by: 4) {
                guard !Task.isCancelled else { return }
                let batch = Array(seasons[startIndex..<min(startIndex + 4, seasons.count)])
                let batchResponses = try await withThrowingTaskGroup(of: TVSeasonDetails.self) { group in
                    for season in batch {
                        group.addTask {
                            try await client.televisionSeason(id: entry.tmdbID, seasonNumber: season.seasonNumber)
                        }
                    }
                    var responses: [TVSeasonDetails] = []
                    for try await response in group { responses.append(response) }
                    return responses
                }
                seasonResponses.append(contentsOf: batchResponses)
            }
            guard !Task.isCancelled else { return }
            let writer = EpisodeProgressWriter(modelContainer: modelContext.container)
            let allAiredWatched = try await writer.hasWatchedAllAiredEpisodes(
                seriesID: entry.tmdbID,
                episodes: seasonResponses.flatMap(\.episodes),
                todayISODate: Self.todayISODate
            )
            guard allAiredWatched else { return }

            let previousIDs = returnWatchIDsRaw
            let previousStatus = entry.statusRawValue
            let previousUpdatedAt = entry.dateUpdated
            setReturnWatchEnabled(true)
            entry.status = .watched
            do {
                try modelContext.save()
                persistenceError = nil
                synchronizeNotificationsAfterLibraryChange()
            } catch {
                returnWatchIDsRaw = previousIDs
                entry.statusRawValue = previousStatus
                entry.dateUpdated = previousUpdatedAt
                persistenceError = error.localizedDescription
                throw error
            }
        } catch {
            if persistenceError == nil {
                persistenceError = "Seriens återkomstbevakning kunde inte uppdateras just nu."
            }
        }
    }

    private static var todayISODate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: .now)
    }

    @MainActor
    private func registerEpisodeRewatch(_ episode: TVEpisode) {
        let stableID = EpisodeProgress.makeStableID(
            seriesID: item.id,
            seasonNumber: episode.seasonNumber,
            episodeNumber: episode.episodeNumber
        )

        // The context-menu action can outlive the row state that created it.
        // Recheck persisted progress and share the same per-episode write gate
        // as the watched/unwatched toggle before recording another viewing.
        guard !pendingEpisodeWrites.contains(stableID),
              episodeProgressEntries.contains(where: {
                  $0.stableID == stableID && $0.isWatched
              }) else { return }
        guard pendingEpisodeWrites.insert(stableID).inserted else { return }
        defer { pendingEpisodeWrites.remove(stableID) }

        let event = EpisodeWatchEvent(seriesID: item.id, episode: episode)
        modelContext.insert(event)

        do {
            try modelContext.save()
            persistenceError = nil
        } catch {
            let saveError = error.localizedDescription
            modelContext.delete(event)
            persistenceError = saveError
        }
    }

    private func seasonProgressLabel(for season: TVSeason, watchedCount: Int) -> String {
        watchedCount == 0
            ? "\(season.episodeCount) avsnitt"
            : "\(season.episodeCount) avsnitt · \(watchedCount) sedda"
    }

    private func isEpisodeWatched(_ episode: TVEpisode) -> Bool {
        let id = EpisodeProgress.makeStableID(
            seriesID: item.id,
            seasonNumber: episode.seasonNumber,
            episodeNumber: episode.episodeNumber
        )
        return episodeProgressEntries.first { $0.stableID == id }?.isWatched ?? false
    }

    private func toggleEpisodeProgress(_ episode: TVEpisode) {
        let stableID = EpisodeProgress.makeStableID(
            seriesID: item.id,
            seasonNumber: episode.seasonNumber,
            episodeNumber: episode.episodeNumber
        )
        guard pendingEpisodeWrites.insert(stableID).inserted else { return }

        let currentlyWatched = optimisticWatchedStates[stableID]
            ?? watchedEpisodeIDs.contains(stableID)
        let targetWatched = !currentlyWatched

        // Update the row and its season/series counters immediately. Persistence
        // runs on a dedicated SwiftData model actor.
        setOptimisticWatchedState(targetWatched, for: episode)

        Task { @MainActor in
            defer { pendingEpisodeWrites.remove(stableID) }
            do {
                let writer = EpisodeProgressWriter(modelContainer: modelContext.container)
                try await writer.setWatched(targetWatched, seriesID: item.id, episode: episode)
                persistenceError = nil
            } catch {
                setOptimisticWatchedState(currentlyWatched, for: episode, keepOverride: false)
                persistenceError = error.localizedDescription
            }
        }
    }

    @MainActor
    private func refreshSavedMetadata() async {
        guard let entry = libraryEntry,
              (
                  entry.posterPath?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("/") != true
                  || entry.backdropPath?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false
                  || entry.overview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              ),
              TMDBConfiguration.isConfigured else { return }
        do {
            let metadata = try await TMDBConfiguration.makeClient().details(for: item)
            guard !Task.isCancelled else { return }
            let previous = (
                title: entry.title,
                overview: entry.overview,
                posterPath: entry.posterPath,
                backdropPath: entry.backdropPath,
                releaseDate: entry.releaseDate,
                voteAverage: entry.voteAverage
            )
            entry.title = metadata.title
            entry.overview = metadata.overview
            entry.posterPath = TMDBArtworkPath.repaired(existing: entry.posterPath, replacement: metadata.posterPath)
            entry.backdropPath = TMDBArtworkPath.repaired(existing: entry.backdropPath, replacement: metadata.backdropPath)
            entry.releaseDate = metadata.releaseDate
            entry.voteAverage = metadata.voteAverage
            do {
                try modelContext.save()
                persistenceError = nil
            } catch {
                // Restore only the metadata touched by this refresh. A global
                // rollback could discard unrelated pending user changes.
                entry.title = previous.title
                entry.overview = previous.overview
                entry.posterPath = previous.posterPath
                entry.backdropPath = previous.backdropPath
                entry.releaseDate = previous.releaseDate
                entry.voteAverage = previous.voteAverage
                persistenceError = "Titelinformationen kunde inte sparas: \(error.localizedDescription)"
            }
        } catch {
            // Keep the imported record intact; metadata can be retried next time.
        }
    }

    private func loadTitleDetails() async {
        guard !isLoadingTitleDetails, (!hasLoadedTitleDetails || titleDetailsError != nil) else { return }
        guard TMDBConfiguration.isConfigured else {
            titleDetailsError = "Lägg till din TMDB-token för att visa titelns fakta."
            return
        }
        let loadStart = ProcessInfo.processInfo.systemUptime
        isLoadingTitleDetails = true
        titleDetailsError = nil
        defer { isLoadingTitleDetails = false }
        do {
            let details = try await TMDBConfiguration.makeClient().titleDetails(for: item)
            guard !Task.isCancelled else { return }
            titleDetails = details
            hasLoadedTitleDetails = true
            WatchlistPerformanceLog.measure("detail.title_details.ready", since: loadStart)
        } catch {
            guard !Task.isCancelled else { return }
            titleDetailsError = "Titelns fakta kunde inte hämtas just nu."
            WatchlistPerformanceLog.measure("detail.title_details.failed", since: loadStart)
        }
    }

    @ViewBuilder
    private var titleMetadataSection: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Betyg och fakta")
                        .font(.system(size: 19, weight: .bold, design: .serif))
                        .foregroundStyle(DetailPalette.primaryText)
                    Text("BETYG FRÅN FLERA KÄLLOR · FAKTA FRÅN TMDB")
                        .font(.system(size: 8, weight: .heavy))
                        .tracking(1.35)
                        .foregroundStyle(DetailPalette.mutedText)
                }
                Spacer()
                if isLoadingTitleDetails || isLoadingMDBListRatings {
                    ProgressView().tint(DetailPalette.accent)
                }
            }

            if MDBListConfiguration.isConfigured {
                if let mdblistRatingsError {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(mdblistRatingsError)
                            .font(.system(size: 10))
                            .foregroundStyle(DetailPalette.mutedText)
                        Button {
                            Task { await loadMDBListRatings() }
                        } label: {
                            Label("Försök igen", systemImage: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(DetailPalette.accent)
                        }
                        .disabled(isLoadingMDBListRatings)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else if !mdblistRatings.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(mdblistRatings) { rating in
                            ratingSourceTile(rating)
                        }
                    }
                    Text("Varje källa använder sin egen betygsskala. Tillgänglighet och röstunderlag varierar mellan titlar.")
                        .font(.system(size: 9))
                        .foregroundStyle(DetailPalette.mutedText)
                } else if !isLoadingMDBListRatings {
                    Text("Inga externa betyg hittades för den här titeln.")
                        .font(.system(size: 10))
                        .foregroundStyle(DetailPalette.mutedText)
                }
            }

            if let titleDetailsError {
                VStack(alignment: .leading, spacing: 7) {
                    Text(titleDetailsError)
                        .font(.system(size: 10))
                        .foregroundStyle(DetailPalette.mutedText)
                    Button {
                        Task { await loadTitleDetails() }
                    } label: {
                        Label("Försök igen", systemImage: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DetailPalette.accent)
                    }
                    .disabled(isLoadingTitleDetails)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if hasAvailableTitleFacts {
                VStack(alignment: .leading, spacing: 13) {
                    Text("FAKTA")
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(1.5)
                        .foregroundStyle(DetailPalette.accent)

                    LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 15) {
                        if let runtime = titleDetails?.displayRuntime, runtime > 0 {
                            factLine(icon: "clock", title: item.kind == .movie ? "Speltid" : "Avsnittslängd", value: "\(runtime) min")
                        }
                        if item.kind == .television, let seasons = titleDetails?.numberOfSeasons {
                            factLine(icon: "rectangle.stack", title: "Säsonger", value: "\(seasons)")
                            factLine(icon: "play.rectangle", title: "Avsnitt", value: "\(titleDetails?.numberOfEpisodes ?? 0)")
                        }
                        if let date = formattedReleaseDate {
                            factLine(icon: "calendar", title: item.kind == .movie ? "Premiär" : "Startade", value: date)
                        }
                        if let status = titleDetails?.status, !status.isEmpty {
                            factLine(icon: "dot.radiowaves.left.and.right", title: "Status", value: status)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(17)
                .background(LinearGradient(colors: [Color(hex: 0x263D56), DetailPalette.surface], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(DetailPalette.accent.opacity(0.22), lineWidth: 1))
            } else if hasLoadedTitleDetails && titleDetailsError == nil {
                HStack(spacing: 10) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(DetailPalette.mutedText)
                    Text("Fakta saknas för den här titeln.")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DetailPalette.mutedText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(15)
                .background(DetailPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if let genres = titleDetails?.genres, !genres.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(genres) { genre in
                            Text(genre.name.uppercased())
                                .font(.system(size: 9, weight: .bold))
                                .tracking(0.7)
                                .foregroundStyle(DetailPalette.primaryText)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(DetailPalette.surfaceElevated, in: Capsule())
                                .overlay(Capsule().stroke(DetailPalette.hairline, lineWidth: 1))
                        }
                    }
                }
            }

            if let tagline = titleDetails?.tagline, !tagline.isEmpty {
                Text("“\(tagline)”")
                    .font(.system(size: 15, weight: .medium, design: .serif))
                    .italic()
                    .foregroundStyle(DetailPalette.secondaryText)
                    .padding(.leading, 13)
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2).fill(DetailPalette.accent).frame(width: 3)
                    }
            }
        }
        .padding(16)
        .background(
            LinearGradient(colors: [DetailPalette.surface, DetailPalette.background], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(DetailPalette.hairline, lineWidth: 1))
        .padding(.horizontal, 20)
        .task(id: item.stableID) { await loadMDBListRatings() }
    }

    private var hasAvailableTitleFacts: Bool {
        let hasRuntime = (titleDetails?.displayRuntime ?? 0) > 0
        let hasTelevisionCounts = item.kind == .television && titleDetails?.numberOfSeasons != nil
        let hasDate = formattedReleaseDate != nil
        let hasStatus = !(titleDetails?.status?.isEmpty ?? true)
        return hasRuntime || hasTelevisionCounts || hasDate || hasStatus
    }

    private func factLine(icon: String, title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DetailPalette.accent)
                .frame(width: 30, height: 30)
                .background(DetailPalette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            Text(title.uppercased())
                .font(.system(size: 8, weight: .heavy))
                .tracking(0.7)
                .foregroundStyle(DetailPalette.secondaryText)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(DetailPalette.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    private var formattedReleaseDate: String? {
        guard let rawDate = item.releaseDate else { return nil }
        return TMDBReleaseDateFormatting.displayDate(from: rawDate)
    }

    @ViewBuilder
    private func ratingSourceTile(_ rating: MDBListRating) -> some View {
        let tile = VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                ratingSourceMark(rating.source)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(rating.displayValue)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DetailPalette.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if let scale = rating.scaleLabel {
                        Text(scale)
                            .font(.system(size: 7, weight: .heavy))
                            .tracking(0.8)
                            .foregroundStyle(DetailPalette.accent)
                    }
                }
            }
            HStack(spacing: 5) {
                if let votes = rating.votes, votes > 0 {
                    Image(systemName: "person.2")
                        .font(.system(size: 8, weight: .semibold))
                    Text("\(votes.formatted()) röster")
                        .font(.system(size: 8, weight: .medium))
                } else {
                    Text(rating.displaySource.uppercased())
                        .font(.system(size: 8, weight: .semibold))
                        .tracking(0.5)
                }
                Spacer(minLength: 0)
                if verifiedMDBListSourceURL(rating.url) != nil {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8, weight: .bold))
                }
            }
            .foregroundStyle(DetailPalette.mutedText)
            .lineLimit(1)
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 91, alignment: .leading)
        .background(DetailPalette.surfaceElevated, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(DetailPalette.hairline, lineWidth: 1))

        if let sourceURL = verifiedMDBListSourceURL(rating.url) {
            Link(destination: sourceURL) { tile }
                .buttonStyle(.plain)
                .accessibilityLabel("\(rating.displaySource), betyg \(rating.displayValue). Öppna betygskällan.")
        } else {
            tile.accessibilityLabel("\(rating.displaySource), betyg \(rating.displayValue)")
        }
    }

    @ViewBuilder
    private func ratingSourceMark(_ source: String) -> some View {
        let key = source.lowercased()
        switch key {
        case "imdb":
            Text("IMDb")
                .font(.system(size: 12, weight: .black, design: .rounded))
                .foregroundStyle(Color(hex: 0x111111))
                .padding(.horizontal, 6).padding(.vertical, 4)
                .background(Color(hex: 0xF5C518), in: RoundedRectangle(cornerRadius: 5))
        case "letterboxd":
            HStack(spacing: 3) {
                ForEach([Color(hex: 0xFF8000), Color(hex: 0x00C030), Color(hex: 0x40BCF4)], id: \.self) { color in
                    RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 5, height: 15)
                }
                Text("letterboxd")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DetailPalette.primaryText)
            }
        case "metacritic":
            Text("M")
                .font(.system(size: 12, weight: .black))
                .foregroundStyle(.white)
                .frame(width: 23, height: 23)
                .background(Color(hex: 0x66CC33), in: RoundedRectangle(cornerRadius: 5))
        case "metacriticuser":
            Text("MC USER")
                .font(.system(size: 10, weight: .black))
                .foregroundStyle(DetailPalette.primaryText)
        case "rottentomatoes", "tomatoes", "tomato":
            HStack(spacing: 6) {
                TomatoRatingGlyph()
                    .fill(Color(hex: 0xE5443D))
                    .frame(width: 22, height: 22)
                    .overlay(alignment: .top) {
                        Image(systemName: "leaf.fill")
                            .font(.system(size: 8, weight: .black))
                            .foregroundStyle(Color(hex: 0x31864A))
                            .offset(y: -3)
                    }
                VStack(alignment: .leading, spacing: 1) {
                    Text("ROTTEN")
                    Text("TOMATOES")
                }
                .font(.system(size: 8, weight: .black))
                .tracking(0.25)
                .foregroundStyle(DetailPalette.primaryText)
            }
        case "trakt":
            HStack(spacing: 5) {
                TraktRatingGlyph()
                    .stroke(
                        Color(hex: 0xED1C24),
                        style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: 19, height: 19)
                Text("trakt")
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .tracking(-0.45)
                    .foregroundStyle(Color(hex: 0xED1C24))
            }
        case "tmdb":
            HStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color(hex: 0x01B4E4))
                        .frame(width: 23, height: 23)
                    Text("T")
                        .font(.system(size: 15, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                }
                Text("tmdb")
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(Color(hex: 0x01B4E4))
            }
        case "popcorn":
            HStack(spacing: 4) {
                Image(systemName: "popcorn.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(hex: 0xF4B942))
                Text("POPCORN")
                    .font(.system(size: 8, weight: .black))
                    .foregroundStyle(DetailPalette.primaryText)
            }
        case "rogerebert":
            Text("RogerEbert")
                .font(.system(size: 10, weight: .bold, design: .serif))
                .italic()
                .foregroundStyle(DetailPalette.primaryText)
        default:
            Text(ratingMarkText(source))
                .font(.system(size: 11, weight: .black, design: .rounded))
                .foregroundStyle(DetailPalette.primaryText)
        }
    }

    private struct TraktRatingGlyph: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.width * 0.12, y: rect.height * 0.53))
            path.addLine(to: CGPoint(x: rect.width * 0.39, y: rect.height * 0.80))
            path.addLine(to: CGPoint(x: rect.width * 0.89, y: rect.height * 0.20))
            return path
        }
    }

    private struct TomatoRatingGlyph: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            let w = rect.width
            let h = rect.height
            path.move(to: CGPoint(x: w * 0.50, y: h * 0.22))
            path.addCurve(to: CGPoint(x: w * 0.08, y: h * 0.48),
                          control1: CGPoint(x: w * 0.28, y: h * 0.16),
                          control2: CGPoint(x: w * 0.06, y: h * 0.25))
            path.addCurve(to: CGPoint(x: w * 0.50, y: h * 0.96),
                          control1: CGPoint(x: w * 0.02, y: h * 0.83),
                          control2: CGPoint(x: w * 0.25, y: h * 0.98))
            path.addCurve(to: CGPoint(x: w * 0.92, y: h * 0.48),
                          control1: CGPoint(x: w * 0.75, y: h * 0.98),
                          control2: CGPoint(x: w * 0.98, y: h * 0.83))
            path.addCurve(to: CGPoint(x: w * 0.50, y: h * 0.22),
                          control1: CGPoint(x: w * 0.94, y: h * 0.25),
                          control2: CGPoint(x: w * 0.72, y: h * 0.16))
            path.closeSubpath()
            return path
        }
    }


    private func ratingMarkText(_ source: String) -> String {
        switch source.lowercased() {
        case "myanimelist": "MAL"
        case "metacriticuser": "MC USER"
        default: String(source.prefix(10)).uppercased()
        }
    }

    private func loadTelevisionSeasons() async {
        guard item.kind == .television, televisionSeasons.isEmpty, !isLoadingSeasons else { return }
        guard TMDBConfiguration.isConfigured else {
            seasonError = "Lägg till din TMDB-token för att visa säsonger och avsnitt."
            return
        }

        let loadStart = ProcessInfo.processInfo.systemUptime
        isLoadingSeasons = true
        seasonError = nil
        defer { isLoadingSeasons = false }

        do {
            let details = try await TMDBConfiguration.makeClient().televisionDetails(id: item.id)
            guard !Task.isCancelled else { return }
            televisionSeasons = details.regularSeasons
            nextEpisodeToAir = details.nextEpisodeToAir
            lastEpisodeToAir = details.lastEpisodeToAir
            WatchlistPerformanceLog.measure("detail.seasons.ready seasons=\(details.regularSeasons.count) episodes=\(details.regularSeasons.reduce(0) { $0 + $1.episodeCount })", since: loadStart)
            if let entry = libraryEntry {
                let previousEpisodeTotalCount = entry.episodeTotalCount
                let previousNextEpisodeTitle = entry.nextEpisodeTitle
                let previousNextEpisodeCode = entry.nextEpisodeCode
                let previousNextEpisodeAirDate = entry.nextEpisodeAirDate

                entry.episodeTotalCount = details.regularSeasons.reduce(0) { $0 + $1.episodeCount }
                entry.nextEpisodeTitle = details.nextEpisodeToAir?.name
                entry.nextEpisodeCode = details.nextEpisodeToAir?.displayCode
                entry.nextEpisodeAirDate = details.nextEpisodeToAir?.airDate

                do {
                    try modelContext.save()
                    persistenceError = nil
                } catch {
                    let saveError = error.localizedDescription
                    entry.episodeTotalCount = previousEpisodeTotalCount
                    entry.nextEpisodeTitle = previousNextEpisodeTitle
                    entry.nextEpisodeCode = previousNextEpisodeCode
                    entry.nextEpisodeAirDate = previousNextEpisodeAirDate
                    persistenceError = saveError
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            seasonError = error.localizedDescription
        }
    }

    @MainActor
    private func toggleSeason(_ season: TVSeason) async {
        if expandedSeason == season.seasonNumber,
           episodesBySeason[season.seasonNumber] != nil {
            expandedSeason = nil
            return
        }

        // Only one season request may be active at a time. Without this guard,
        // tapping another season could replace loadingSeasonNumber and let the
        // first request's defer clear the indicator while the second is running.
        guard loadingSeasonNumber == nil else { return }

        expandedSeason = season.seasonNumber
        guard episodesBySeason[season.seasonNumber] == nil else { return }

        seasonEpisodeErrors[season.seasonNumber] = nil
        loadingSeasonNumber = season.seasonNumber
        defer { loadingSeasonNumber = nil }

        do {
            let details = try await TMDBConfiguration.makeClient().televisionSeason(
                id: item.id,
                seasonNumber: season.seasonNumber
            )
            guard !Task.isCancelled else { return }
            episodesBySeason[season.seasonNumber] = details.episodes.sorted {
                $0.episodeNumber < $1.episodeNumber
            }
        } catch {
            guard !Task.isCancelled else { return }
            seasonEpisodeErrors[season.seasonNumber] = error.localizedDescription
        }
    }


    private func verifiedMDBListSourceURL(_ rawValue: String?) -> URL? {
        guard let rawValue,
              let url = URL(string: rawValue),
              url.scheme?.lowercased() == "https",
              url.host != nil else { return nil }
        return url
    }

    private func loadMDBListRatings() async {
        guard !isLoadingMDBListRatings,
              (!hasLoadedMDBListRatings || mdblistRatingsError != nil),
              MDBListConfiguration.isConfigured else { return }
        isLoadingMDBListRatings = true
        mdblistRatingsError = nil
        defer { isLoadingMDBListRatings = false }
        do {
            let ratings = try await MDBListConfiguration.makeClient().ratings(for: item)
            guard !Task.isCancelled else { return }
            mdblistRatings = ratings
            hasLoadedMDBListRatings = true
        } catch {
            guard !Task.isCancelled else { return }
            mdblistRatingsError = error.localizedDescription
        }
    }

    private var sourceNote: some View {
        HStack(spacing: 7) {
            Image(systemName: "info.circle")
            Text("Titelinformation från TMDB. Externa betyg hämtas via MDBList.")
        }
        .font(.system(size: 10))
        .foregroundStyle(DetailPalette.mutedText)
        .padding(.horizontal, 20)
    }

    private func metadataText(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(DetailPalette.secondaryText)
    }

    private func updatePersonalNotes(_ notes: String) {
        let existingEntry = libraryEntry
        let previousNotes = existingEntry?.personalNotes
        let previousUpdatedAt = existingEntry?.dateUpdated
        let entry = existingEntry ?? LibraryEntry(item: item)
        if existingEntry == nil {
            modelContext.insert(entry)
        }
        entry.personalNotes = notes
        entry.dateUpdated = .now

        do {
            try modelContext.save()
            persistenceError = nil
        } catch {
            let saveError = error.localizedDescription
            if let previousUpdatedAt {
                entry.personalNotes = previousNotes ?? ""
                entry.dateUpdated = previousUpdatedAt
            } else {
                modelContext.delete(entry)
            }
            persistenceError = saveError
        }
    }

    private func updatePersonalRating(_ rating: Int?) {
        let existingEntry = libraryEntry
        let previousRating = existingEntry?.personalRating
        let previousUpdatedAt = existingEntry?.dateUpdated
        let entry = existingEntry ?? LibraryEntry(item: item)
        if existingEntry == nil {
            modelContext.insert(entry)
        }
        entry.personalRating = rating
        entry.dateUpdated = .now

        do {
            try modelContext.save()
            persistenceError = nil
        } catch {
            let saveError = error.localizedDescription
            if let previousUpdatedAt {
                entry.personalRating = previousRating
                entry.dateUpdated = previousUpdatedAt
            } else {
                modelContext.delete(entry)
            }
            persistenceError = saveError
        }
    }

    private func sectionLabel(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 9, weight: .bold))
            .tracking(1.7)
            .foregroundStyle(DetailPalette.accent)
    }
}


private struct SimilarTitleTile: View {
    let item: MediaItem

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Group {
                if let url = item.posterURL {
                    LazyImage(url: url) { state in
                        if let image = state.image {
                            image.resizable().scaledToFill()
                        } else if state.error != nil {
                            artworkLoadFailurePlaceholder
                        } else {
                            placeholder
                        }
                    }
                    .processors([ImageProcessors.Resize(
                        size: CGSize(width: 336, height: 474),
                        contentMode: .aspectFill
                    )])
            .onDisappear(.lowerPriority)
                } else {
                    placeholder
                }
            }
            .frame(width: 112, height: 158)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(item.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DetailPalette.primaryText)
                .lineLimit(2)
                .frame(width: 112, alignment: .leading)
            if item.voteAverage > 0 {
                Label(String(format: "%.1f", item.voteAverage), systemImage: "star.fill")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(DetailPalette.secondaryText)
            }
        }
        .frame(width: 112, alignment: .leading)
    }

    private var artworkLoadFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(DetailPalette.surfaceElevated)
            .overlay {
                VStack(spacing: 5) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 19, weight: .light))
                    Text("Bilden kunde inte laddas")
                        .font(.system(size: 8, weight: .medium))
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(DetailPalette.mutedText)
                .padding(6)
            }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(DetailPalette.surfaceElevated)
            .overlay {
                Image(systemName: item.kind == .movie ? "film" : "tv")
                    .foregroundStyle(DetailPalette.mutedText)
            }
    }
}

private struct InlineYouTubePlayer: UIViewRepresentable {
    let videoKey: String

    final class Coordinator {
        var loadedVideoKey: String?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // SwiftUI can call updateUIView for unrelated state changes while the
        // user is watching a trailer. Reloading the iframe on every update
        // resets playback, so only navigate when the selected video changes.
        guard context.coordinator.loadedVideoKey != videoKey else { return }
        context.coordinator.loadedVideoKey = videoKey

        let safeKey = videoKey.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"></head>
        <body style="margin:0;background:#000;overflow:hidden">
        <iframe width="100%" height="100%" src="https://www.youtube-nocookie.com/embed/\(safeKey)?playsinline=1&rel=0"
        frameborder="0" allow="accelerometer; encrypted-media; gyroscope; picture-in-picture; web-share" allowfullscreen></iframe>
        </body></html>
        """
        webView.loadHTMLString(html, baseURL: URL(string: "https://www.youtube-nocookie.com"))
    }
}