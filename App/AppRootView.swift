import SwiftUI
import SwiftData

struct AppRootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = 0
    // Keep each NavigationStack stable for the lifetime of the TabView.
    // Only mount the feature content on first selection to avoid six feature
    // trees, SwiftData queries and startup tasks competing at launch.
    @State private var loadedTabs: Set<Int> = [0]
    @State private var isCalendarPresented = false
    @State private var hasCompletedInitialNotificationSync = false

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                Group {
                    if loadedTabs.contains(0) {
                        HomeView(
                            onExplore: { selectedTab = 1 },
                            onCalendar: { isCalendarPresented = true },
                            isActive: selectedTab == 0
                        )
                        .navigationDestination(isPresented: $isCalendarPresented) {
                            PremiereCalendarView()
                        }
                        .navigationDestination(for: MediaItem.self) { item in
                            MediaDetailView(item: item)
                        }
                    } else {
                        Color.clear
                    }
                }
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(0)
            .tabItem {
                Label("Home", systemImage: "house.fill")
            }

            NavigationStack {
                Group {
                    if loadedTabs.contains(1) {
                        DiscoverView()
                    } else {
                        Color.clear
                    }
                }
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(1)
            .tabItem {
                Label("Discover", systemImage: "sparkle.magnifyingglass")
            }

            NavigationStack {
                Group {
                    if loadedTabs.contains(2) {
                        ProgressDashboardView()
                    } else {
                        Color.clear
                    }
                }
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(2)
            .tabItem {
                Label("Progress", systemImage: "chart.bar.xaxis")
            }

            NavigationStack {
                Group {
                    if loadedTabs.contains(3) {
                        UpcomingView()
                            .navigationDestination(for: MediaItem.self) { item in
                                MediaDetailView(item: item)
                            }
                    } else {
                        Color.clear
                    }
                }
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(3)
            .tabItem {
                Label("Upcoming", systemImage: "calendar.badge.clock")
            }

            NavigationStack {
                Group {
                    if loadedTabs.contains(4) {
                        LibraryView()
                    } else {
                        Color.clear
                    }
                }
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(4)
            .tabItem {
                Label("Library", systemImage: "books.vertical.fill")
            }

            NavigationStack {
                MoreView()
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(5)
            .tabItem {
                Label("Settings", systemImage: "gearshape")
            }
        }
        .environment(\.locale, Locale(identifier: "en_001"))
        .tint(WatchlistColor.accent)
        .toolbarBackground(WatchlistColor.background, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(.dark, for: .tabBar)
        .onChange(of: selectedTab) { _, newValue in
            let isFirstLoad = loadedTabs.insert(newValue).inserted
            WatchlistPerformanceLog.mark("navigation.tab_changed=\(newValue) firstLoad=\(isFirstLoad)")
        }
        .task(id: scenePhase) {
            // A scene-bound task is cancelled when the app leaves the active
            // state, so delayed refreshes and in-flight work do not continue
            // unnecessarily in the background.
            guard scenePhase == .active else { return }
            // Keep the first interactive minute free from the full-library
            // notification metadata pass. It can issue many sequential TMDB
            // requests for a large library, so defer it until the user has had
            // time to navigate and settle into the app.
            let delay: UInt64 = hasCompletedInitialNotificationSync
                ? 30_000_000_000
                : 60_000_000_000
            do {
                try await Task.sleep(nanoseconds: delay)
                try Task.checkCancellation()
                WatchlistPerformanceLog.mark("notification_sync.app_triggered initial=\(!hasCompletedInitialNotificationSync) delaySeconds=\(Int(delay / 1_000_000_000))")
                let syncStart = ProcessInfo.processInfo.systemUptime
                let didSynchronize = await synchronizeNotifications()
                WatchlistPerformanceLog.measure(
                    "notification_sync.app_completed success=\\(didSynchronize)",
                    since: syncStart
                )
                try Task.checkCancellation()
                hasCompletedInitialNotificationSync = didSynchronize
            } catch {
                // A later active transition can retry the refresh.
            }
        }
    }

    @MainActor
    private func synchronizeNotifications(force: Bool = false) async -> Bool {
        // Always call the service: when notifications are disabled it must
        // remove previously scheduled app-managed requests before returning.
        do {
            let result = try await WatchlistNotificationService.synchronize(
                in: modelContext,
                force: force
            )
            WatchlistPerformanceLog.mark(
                "notification_sync.app_result scheduled=\\(result.scheduled) skipped=\\(result.skipped)"
            )
            return true
        } catch is CancellationError {
            WatchlistPerformanceLog.mark("notification_sync.app_cancelled")
            return false
        } catch {
            WatchlistPerformanceLog.mark(
                "notification_sync.app_failed error=\\(error.localizedDescription)"
            )
            return false
        }
    }
}
