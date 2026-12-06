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
                MoreView()
            }
            .tag(4)
            .tabItem {
                Label("More", systemImage: "ellipsis")
            }
        }
        .tint(WatchlistColor.accent)
    }
}
