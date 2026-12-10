import SwiftUI
import SwiftData

struct AppRootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = 0
    @State private var isCalendarPresented = false

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                HomeView(
                    onExplore: { selectedTab = 1 },
                    onCalendar: { isCalendarPresented = true }
                )
                .navigationDestination(isPresented: $isCalendarPresented) {
                    PremiereCalendarView()
                }
                .navigationDestination(for: MediaItem.self) { item in
                    MediaDetailView(item: item)
                }
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(0)
            .tabItem {
                Label("Hem", systemImage: "house.fill")
            }

            NavigationStack {
                DiscoverView()
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(1)
            .tabItem {
                Label("Upptäck", systemImage: "sparkle.magnifyingglass")
            }

            NavigationStack {
                ProgressDashboardView()
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(2)
            .tabItem {
                Label("Progress", systemImage: "chart.bar.xaxis")
            }

            NavigationStack {
                UpcomingView()
                    .navigationDestination(for: MediaItem.self) { item in
                        MediaDetailView(item: item)
                    }
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(3)
            .tabItem {
                Label("Kommande", systemImage: "calendar.badge.clock")
            }

            NavigationStack {
                LibraryView()
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(4)
            .tabItem {
                Label("Bibliotek", systemImage: "books.vertical.fill")
            }

            NavigationStack {
                MoreView()
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(5)
            .tabItem {
                Label("Mer", systemImage: "ellipsis")
            }
        }
        .tint(WatchlistColor.accent)
        .toolbarBackground(WatchlistColor.background, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(.dark, for: .tabBar)
        .task {
            await synchronizeNotifications()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await synchronizeNotifications() }
        }
        .onChange(of: selectedTab) { _, tab in
            guard tab == 3 || tab == 5 else { return }
            // Respect the service's six-hour throttle. Forcing a full TMDB scan
            // every time these tabs open would create avoidable network traffic.
            Task { await synchronizeNotifications() }
        }
    }

    @MainActor
    private func synchronizeNotifications(force: Bool = false) async {
        // Always call the service: when notifications are disabled it must
        // remove previously scheduled app-managed requests before returning.
        do {
            _ = try await WatchlistNotificationService.synchronize(in: modelContext, force: force)
        } catch {
            // Notification refresh is non-critical and will retry next time the app becomes active.
        }
    }
}
