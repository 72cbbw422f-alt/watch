import SwiftUI

struct AppRootView: View {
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
                LibraryView()
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(3)
            .tabItem {
                Label("Bibliotek", systemImage: "books.vertical.fill")
            }

            NavigationStack {
                MoreView()
            }
            .toolbarBackground(WatchlistColor.background, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .tag(4)
            .tabItem {
                Label("More", systemImage: "ellipsis")
            }
        }
        .tint(WatchlistColor.accent)
        .toolbarBackground(WatchlistColor.background, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(.dark, for: .tabBar)
    }
}
