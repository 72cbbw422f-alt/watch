import SwiftUI
import SwiftData

@main
struct WatchlistApp: App {
    init() {
        // Nuke's shared pipeline uses URLSession's shared URL cache by default.
        // Keep artwork available between screens and launches instead of repeatedly
        // downloading posters. All poster views use NukeUI's LazyImage pipeline.
        URLCache.shared = URLCache(
            memoryCapacity: 80 * 1024 * 1024,
            diskCapacity: 250 * 1024 * 1024,
            diskPath: "watchlist-artwork"
        )
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .preferredColorScheme(.dark)
                .modelContainer(for: [LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self, MovieWatchEvent.self, ImportedWorkRating.self, PremiereReminder.self, CustomList.self, CustomListItem.self])
        }
    }
}
