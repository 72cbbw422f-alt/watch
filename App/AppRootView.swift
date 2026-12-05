import SwiftUI

struct AppRootView: View {
    @State private var selectedTab = 0
    @State private var openPremieresFromHome = false

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                HomeView(
                    onExplore: { selectedTab = 1 },
                    onCalendar: {
                        openPremieresFromHome = true
                        selectedTab = 4
                    }
                )
            }
            .tag(0)
            .tabItem {
                Label("Hem", systemImage: "house.fill")
            }

            NavigationStack {
                DiscoverView()
            }
            .tag(1)
            .tabItem {
                Label("Upptäck", systemImage: "sparkle.magnifyingglass")
            }

            NavigationStack {
                ProgressDashboardView()
            }
            .tag(2)
            .tabItem {
                Label("Progress", systemImage: "chart.bar.xaxis")
            }

            NavigationStack {
                LibraryView()
            }
            .tag(3)
            .tabItem {
                Label("Bibliotek", systemImage: "books.vertical.fill")
            }

            NavigationStack {
                MoreView(openPremieres: $openPremieresFromHome)
            }
            .tag(4)
            .tabItem {
                Label("More", systemImage: "ellipsis")
            }
        }
        .tint(WatchlistColor.accent)
    }
}
