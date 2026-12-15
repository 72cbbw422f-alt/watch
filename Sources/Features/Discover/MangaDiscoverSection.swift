import SwiftUI
import NukeUI
import Nuke

struct MangaDiscoverSection: View {
    @State private var titles: [MangaTitle] = []
    @State private var selectedTitle: MangaTitle?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var loadRequestID = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("MANGA")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.5)
                        .foregroundStyle(WatchlistColor.accent)
                    Text("Populärt inom manga")
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                        .foregroundStyle(WatchlistColor.primaryText)
                }
                Spacer()
                Text("ANILIST")
                    .font(.system(size: 8, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(WatchlistColor.mutedText)
            }

            if isLoading && titles.isEmpty {
                ProgressView().tint(WatchlistColor.accent).frame(maxWidth: .infinity).padding(.vertical, 22)
            } else if let errorMessage, titles.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Manga kunde inte hämtas")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WatchlistColor.primaryText)
                    Text(errorMessage)
                        .font(.system(size: 10))
                        .foregroundStyle(WatchlistColor.secondaryText)
                    Button("Försök igen") { Task { await load() } }
                        .font(.system(size: 11, weight: .semibold))
                        .tint(WatchlistColor.accent)
                }
            } else if titles.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Inga mangatitlar kunde hämtas")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WatchlistColor.primaryText)
                    Text("AniList returnerade inga titlar just nu.")
                        .font(.system(size: 10))
                        .foregroundStyle(WatchlistColor.secondaryText)
                    Button("Försök igen") { Task { await load() } }
                        .font(.system(size: 11, weight: .semibold))
                        .tint(WatchlistColor.accent)
                }
            } else if !titles.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(titles) { title in
                            Button { selectedTitle = title } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    Group {
                                        if let url = title.coverURL {
                                            LazyImage(url: url) { state in
                                                if let image = state.image {
                                                    image.resizable().scaledToFill()
                                                } else {
                                                    mangaPlaceholder
                                                }
                                            }
                                            .processors([ImageProcessors.Resize(size: CGSize(width: 378, height: 552), contentMode: .aspectFill)])
                                            .onDisappear(.lowerPriority)
                                        } else {
                                            mangaPlaceholder
                                        }
                                    }
                                    .frame(width: 126, height: 184)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    Text(title.displayTitle)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(WatchlistColor.primaryText)
                                        .lineLimit(2)
                                        .frame(width: 126, alignment: .leading)
                                    HStack(spacing: 5) {
                                        if let score = title.averageScore {
                                            Label(String(format: "%.1f", Double(score) / 10), systemImage: "star.fill")
                                        }
                                        if let year = title.year { Text(String(year)) }
                                    }
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(WatchlistColor.secondaryText)
                                }
                                .frame(width: 126, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.trailing, 20)
                }
                .contentMargins(.trailing, -20)
            }
        }
        .task { if titles.isEmpty { await load() } }
        .sheet(item: $selectedTitle) { title in
            MangaDetailSheet(title: title)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    @MainActor
    private func load() async {
        guard !isLoading else { return }
        let requestID = UUID()
        loadRequestID = requestID
        isLoading = true
        errorMessage = nil
        defer {
            if loadRequestID == requestID {
                isLoading = false
            }
        }

        do {
            let fetchedTitles = try await AniListMangaClient().trending()
            guard !Task.isCancelled, loadRequestID == requestID else { return }
            titles = fetchedTitles
        } catch {
            guard !Task.isCancelled, loadRequestID == requestID else { return }
            errorMessage = "Kontrollera internetanslutningen och försök igen."
        }
    }

    private var mangaPlaceholder: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: "book.closed")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }
}

private struct MangaDetailSheet: View {
    let title: MangaTitle

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    HStack(alignment: .top, spacing: 15) {
                        if let url = title.coverURL {
                            LazyImage(url: url) { state in
                                if let image = state.image { image.resizable().scaledToFill() }
                                else { Color.clear }
                            }
                            .frame(width: 112, height: 164)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("MANGA")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(1.5)
                                .foregroundStyle(WatchlistColor.accent)
                            Text(title.displayTitle)
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundStyle(WatchlistColor.primaryText)
                            if let score = title.averageScore {
                                Label(String(format: "%.1f / 10", Double(score) / 10), systemImage: "star.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(WatchlistColor.accent)
                            }
                            if let year = title.year {
                                Text(String(year))
                                    .font(.system(size: 11))
                                    .foregroundStyle(WatchlistColor.secondaryText)
                            }
                            if let chapters = title.chapters {
                                Text("\(chapters) kapitel")
                                    .font(.system(size: 11))
                                    .foregroundStyle(WatchlistColor.secondaryText)
                            }
                        }
                    }
                    if let description = title.description, !description.isEmpty {
                        Text(description.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
                            .font(.system(size: 12))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .lineSpacing(3)
                    }
                    Link(destination: URL(string: "https://anilist.co/manga/\(title.id)")!) {
                        Label("Visa på AniList", systemImage: "arrow.up.right.square")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WatchlistColor.accent)
                    }
                }
                .padding(20)
            }
        }
    }
}
