import SwiftUI
import NukeUI
import Nuke

enum HomeCollection: String, Identifiable {
    case trending
    case popular
    case hiddenGems

    var id: String { rawValue }
    var title: String {
        switch self {
        case .trending: "Trendande"
        case .popular: "Populärt"
        case .hiddenGems: "Dolda pärlor"
        }
    }
    var subtitle: String {
        switch self {
        case .trending: "Det som engagerar just nu"
        case .popular: "Publikfavoriter bland film och serier"
        case .hiddenGems: "Höga betyg och färre röster – värda att upptäcka"
        }
    }
}

struct HomeCollectionView: View {
    let collection: HomeCollection
    @Environment(\.dismiss) private var dismiss
    @State private var items: [MediaItem] = []
    @State private var selectedKind = "Alla"
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var loadRequestID = UUID()

    private var visibleItems: [MediaItem] {
        switch selectedKind {
        case "Filmer": items.filter { $0.kind == .movie && $0.isAllowedForDiscovery }
        case "Serier": items.filter { $0.kind == .television && $0.isAllowedForDiscovery }
        default: items.filter(\.isAllowedForDiscovery)
        }
    }
    private let columns = [GridItem(.adaptive(minimum: 112), spacing: 14)]

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    filter
                    if isLoading && items.isEmpty {
                        ProgressView().tint(WatchlistColor.accent)
                            .frame(maxWidth: .infinity).padding(.top, 70)
                    } else if let errorMessage, items.isEmpty {
                        ContentUnavailableView("Kunde inte hämta titlar",
                            systemImage: "wifi.exclamationmark", description: Text(errorMessage))
                        Button("Försök igen") { Task { await load() } }
                            .tint(WatchlistColor.accent).frame(maxWidth: .infinity)
                    } else if visibleItems.isEmpty {
                        ContentUnavailableView("Inga titlar här ännu",
                            systemImage: "film.stack",
                            description: Text("Prova att byta filter eller försök igen senare."))
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                            ForEach(Array(visibleItems.enumerated()), id: \.element.stableID) { index, item in
                                NavigationLink(value: item) {
                                    CollectionPosterCard(item: item, rank: index + 1)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 36)
            }
            .refreshable { await load() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: MediaItem.self) { MediaDetailView(item: $0) }
        .task { await load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Button { dismiss() } label: {
                    Label("Tillbaka", systemImage: "chevron.left")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(WatchlistColor.accent)
                }
                .accessibilityLabel("Gå tillbaka en sida")
                Spacer()
                Text("\(visibleItems.count) TITLAR")
                    .font(.system(size: 9, weight: .bold)).tracking(1)
                    .foregroundStyle(WatchlistColor.secondaryText)
            }
            Text(collection.title.uppercased())
                .font(.system(size: 9, weight: .bold)).tracking(2)
                .foregroundStyle(WatchlistColor.accent)
            Text(collection.title)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(WatchlistColor.primaryText)
            Text(collection.subtitle)
                .font(.system(size: 13)).foregroundStyle(WatchlistColor.secondaryText)
        }
    }

    private var filter: some View {
        HStack(spacing: 8) {
            ForEach(["Alla", "Filmer", "Serier"], id: \.self) { value in
                Button { selectedKind = value } label: {
                    Text(value)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(selectedKind == value ? WatchlistColor.primaryText : WatchlistColor.secondaryText)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(selectedKind == value ? WatchlistColor.surfaceElevated : .clear, in: Capsule())
                        .overlay(Capsule().stroke(WatchlistColor.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    @MainActor
    private func load() async {
        let requestID = UUID()
        loadRequestID = requestID

        guard TMDBConfiguration.isConfigured else {
            errorMessage = "TMDB är inte konfigurerat."
            isLoading = false
            return
        }

        isLoading = true
        errorMessage = nil
        defer {
            if loadRequestID == requestID {
                isLoading = false
            }
        }

        do {
            let client = TMDBConfiguration.makeClient()
            let fetchedItems: [MediaItem]
            switch collection {
            case .trending: fetchedItems = try await client.trendingThisWeek()
            case .popular: fetchedItems = try await client.popularTitles()
            case .hiddenGems: fetchedItems = try await client.hiddenGems()
            }

            // Ignore an older response if pull-to-refresh or a retry started
            // another request while this collection was loading.
            guard !Task.isCancelled, loadRequestID == requestID else { return }
            items = fetchedItems.filter(\.isAllowedForDiscovery)
        } catch {
            guard !Task.isCancelled, loadRequestID == requestID else { return }
            errorMessage = error.localizedDescription
        }
    }
}

private struct CollectionPosterCard: View {
    let item: MediaItem
    let rank: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .bottomLeading) {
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
                        .processors([ImageProcessors.Resize(size: CGSize(width: 336, height: 492), contentMode: .aspectFill)])
                    } else { placeholder }
                }
                .frame(width: 112, height: 164).clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                Text(String(format: "%02d", rank))
                    .font(.system(size: 25, weight: .black, design: .rounded))
                    .foregroundStyle(.white).padding(8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 11))
            Text(item.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText).lineLimit(2)
                HStack(spacing: 4) {
                    Text(item.kind.displayName.uppercased())
                    if item.voteAverage > 0 {
                        Text("·")
                        Image(systemName: "star.fill").foregroundStyle(WatchlistColor.accent)
                        Text(item.voteAverage.formatted(.number.locale(Locale(identifier: "sv_SE")).precision(.fractionLength(1))))
                    }
                }
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(WatchlistColor.secondaryText)
        }
        .frame(width: 112, alignment: .leading)
    }

    private var artworkLoadFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 16, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 11).fill(WatchlistColor.surfaceElevated)
            .overlay(Image(systemName: item.kind == .movie ? "film" : "tv")
                .foregroundStyle(WatchlistColor.mutedText))
    }
}
