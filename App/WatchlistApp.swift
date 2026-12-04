import SwiftUI
import SwiftData
import Nuke

@main
struct WatchlistApp: App {
    init() {
        // Use an explicit persistent artwork cache. Nuke's default URL cache is
        // separate from URLCache.shared, so configuring the latter does not
        // change the cache used by LazyImage.
        let imageConfiguration = ImagePipeline.Configuration.withDataCache(
            name: "watchlist-artwork",
            sizeLimit: 250 * 1024 * 1024
        )

        // Keep image bursts from competing too aggressively with scrolling,
        // SwiftUI layout and other network work.
        imageConfiguration.dataLoadingQueue.maxConcurrentOperationCount = 2
        imageConfiguration.imageDecodingQueue.maxConcurrentOperationCount = 2
        imageConfiguration.imageProcessingQueue.maxConcurrentOperationCount = 2
        ImagePipeline.shared = ImagePipeline(configuration: imageConfiguration)
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .preferredColorScheme(.dark)
                .modelContainer(for: [LibraryEntry.self, EpisodeProgress.self, EpisodeWatchEvent.self, MovieWatchEvent.self, ImportedWorkRating.self, PremiereReminder.self, CustomList.self, CustomListItem.self])
        }
    }
}
