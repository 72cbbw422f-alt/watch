import SwiftUI

struct AppRootView: View {
    @State private var selectedTab = 0
    @State private var visitedTabs: Set<Int> = [0]

    var body: some View {
        TabView(selection: $selectedTab) {
            Group {
                if visitedTabs.contains(0) {
                    NavigationStack {
                        HomeView(onExplore: { select(1) }, onCalendar: { select(4) })
                    }
                }
            }
            .tag(0)
            .tabItem { Label("Hem", systemImage: "house.fill") }

            Group {
                if visitedTabs.contains(1) {
                    NavigationStack { DiscoverView() }
                }
            }
            .tag(1)
            .tabItem { Label("Upptäck", systemImage: "sparkle.magnifyingglass") }

            Group {
                if visitedTabs.contains(2) {
                    NavigationStack { ProgressDashboardView() }
                }
            }
            .tag(2)
            .tabItem { Label("Progress", systemImage: "play.circle.fill") }

            Group {
                if visitedTabs.contains(3) {
                    NavigationStack { LibraryView() }
                }
            }
            .tag(3)
            .tabItem { Label("Bibliotek", systemImage: "books.vertical.fill") }

            Group {
                if visitedTabs.contains(4) {
                    NavigationStack { PremiereCalendarView() }
                }
            }
            .tag(4)
            .tabItem { Label("Premiärer", systemImage: "calendar.badge.clock") }

            Group {
                if visitedTabs.contains(5) {
                    NavigationStack { BackupSettingsView() }
                }
            }
            .tag(5)
            .tabItem { Label("Profil", systemImage: "person.crop.circle") }
        }
        .tint(WatchlistColor.accent)
        .onChange(of: selectedTab) { _, newValue in
            visitedTabs.insert(newValue)
        }
    }

    private func select(_ tab: Int) {
        visitedTabs.insert(tab)
        selectedTab = tab
    }
}

struct SimpleFeatureView: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 34, weight: .light, design: .rounded))
                    .foregroundStyle(WatchlistColor.accent)
                Text(title)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(WatchlistColor.primaryText)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(WatchlistColor.secondaryText)
                    .multilineTextAlignment(.center)
            }
            .padding(32)
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}
