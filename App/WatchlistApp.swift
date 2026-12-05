import SwiftUI
import SwiftData
import Nuke

@main
struct WatchlistApp: App {
    private let watchlistContainer: ModelContainer?
    private let persistenceError: String?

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

        do {
            watchlistContainer = try WatchlistPersistence.makeContainer()
            persistenceError = nil
        } catch {
            // Do not crash at launch or attempt to create a replacement store.
            // Keep the original data untouched and explain how to recover.
            watchlistContainer = nil
            persistenceError = error.localizedDescription
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let watchlistContainer {
                    AppRootView()
                        .modelContainer(watchlistContainer)
                } else {
                    PersistenceUnavailableView(
                        message: persistenceError ?? "Okänt lagringsfel."
                    )
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}

private struct PersistenceUnavailableView: View {
    let message: String

    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.045, blue: 0.065)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(.orange)

                Text("Watchlist kan inte öppna lagringen")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)

                Text("Dina uppgifter har inte raderats. Appen har stoppat starten för att skydda biblioteket. Starta om appen. Om problemet kvarstår, kontakta support innan du installerar om eller rensar appdata.")
                    .font(.system(size: 14))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.75))

                Text(message)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            }
            .padding(24)
            .frame(maxWidth: 440)
        }
    }
}
