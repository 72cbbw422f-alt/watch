import SwiftUI
import SwiftData

private struct WatchSeriessStat: Identifiable {
    let id: Int
    let title: String
    let count: Int
}

struct WatchStatsView: View {
    @Query(sort: \EpisodeWatchEvent.watchedAt, order: .reverse)
    private var events: [EpisodeWatchEvent]
    @Query(sort: \MovieWatchEvent.watchedAt, order: .reverse)
    private var movieEvents: [MovieWatchEvent]
    @Query private var entries: [LibraryEntry]
    @State private var selectedYear = Calendar.current.component(.year, from: .now)

    private let calendar = Calendar.current
    private let monthSymbols = Calendar.current.monthSymbols

    private var years: [Int] {
        Array(Set(events.map { calendar.component(.year, from: $0.watchedAt) }).union(movieEvents.map { calendar.component(.year, from: $0.watchedAt) })).sorted(by: >)
    }

    private var yearEvents: [EpisodeWatchEvent] {
        events.filter { calendar.component(.year, from: $0.watchedAt) == selectedYear }
    }

    private var yearMovieEvents: [MovieWatchEvent] {
        movieEvents.filter { calendar.component(.year, from: $0.watchedAt) == selectedYear }
    }

    private var uniqueMovies: Int {
        WatchStatisticsCalculator.uniqueMovieCount(yearMovieEvents.map(\.tmdbID))
    }

    private var uniqueEpisodes: Int {
        WatchStatisticsCalculator.uniqueEpisodeCount(yearEvents.map(\.episodeStableID))
    }

    private var rewatchEvents: Int {
        WatchStatisticsCalculator.additionalViewingCount(
            totalEvents: yearEvents.count + yearMovieEvents.count,
            uniqueEpisodes: uniqueEpisodes,
            uniqueMovies: uniqueMovies
        )
    }

    private var monthlyCounts: [Int] {
        WatchStatisticsCalculator.monthlyCounts(
            episodeDates: yearEvents.map(\.watchedAt),
            movieDates: yearMovieEvents.map(\.watchedAt),
            calendar: calendar
        )
    }

    private var topSeriess: [WatchSeriessStat] {
        let names = Dictionary(entries.filter { $0.mediaKind == "tv" || $0.mediaKind == "television" }.map { ($0.tmdbID, $0.title) }, uniquingKeysWith: { first, _ in first })
        let grouped = Dictionary(grouping: yearEvents, by: \.seriesID)
        return grouped.map { id, values in
            WatchSeriessStat(id: id, title: names[id] ?? "Series", count: values.count)
        }.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }.prefix(5).map { $0 }
    }

    private var topMovies: [(id: Int, title: String, count: Int)] {
        let grouped = Dictionary(grouping: yearMovieEvents, by: \.tmdbID)
        return grouped.map { id, values in
            (id: id, title: values.first?.title ?? "Movie", count: values.count)
        }.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }.prefix(5).map { $0 }
    }

    private var maxMonthlyCount: Int { max(monthlyCounts.max() ?? 0, 1) }

    private var mostActiveMonth: String? {
        guard let index = WatchStatisticsCalculator.mostActiveMonthIndex(monthlyCounts) else { return nil }
        return monthSymbols[index].capitalized
    }

    private var averagePerActiveMonth: Double {
        WatchStatisticsCalculator.averagePerActiveMonth(monthlyCounts)
    }

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if events.isEmpty && movieEvents.isEmpty {
                        emptyState
                    } else {
                        metrics
                        viewingInsights
                        monthlySection
                        topSeriessSection
                        topMoviesSection
                        Text("Statistics are based on recorded movie viewings and episode events. Each rewatch counts as a separate viewing. Older progress markers without a history event aren't counted.")
                            .font(.system(size: 10))
                            .foregroundStyle(WatchlistColor.mutedText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: 980, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(20)
                .padding(.bottom, 36)
            }
        }
        .navigationTitle("Year in review")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if !years.contains(selectedYear), let latest = years.first { selectedYear = latest }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("YOUR VIEWING HISTORY")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.8)
                .foregroundStyle(WatchlistColor.accent)
            HStack(alignment: .center) {
                Text("Year in review")
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .foregroundStyle(WatchlistColor.primaryText)
                Spacer()
                Menu {
                    ForEach(years, id: \.self) { year in
                        Button(String(year)) { selectedYear = year }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(String(selectedYear))
                        Image(systemName: "chevron.down")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WatchlistColor.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(WatchlistColor.surface, in: Capsule())
                }
            }
        }
    }

    private var metrics: some View {
        HStack(spacing: 0) {
            metric(value: yearEvents.count + yearMovieEvents.count, label: "VIEWINGS")
            Rectangle().fill(WatchlistColor.hairline).frame(width: 1, height: 36)
            metric(value: uniqueEpisodes, label: "UNIQUE EPISODES")
            Rectangle().fill(WatchlistColor.hairline).frame(width: 1, height: 36)
            metric(value: uniqueMovies, label: "UNIQUE MOVIES")
            Rectangle().fill(WatchlistColor.hairline).frame(width: 1, height: 36)
            metric(value: rewatchEvents, label: "REWATCHES")
        }
        .padding(.vertical, 16)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15))
    }

    private func metric(value: Int, label: String) -> some View {
        VStack(spacing: 5) {
            Text("\(value)")
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .foregroundStyle(WatchlistColor.primaryText)
            Text(label)
                .font(.system(size: 7, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(WatchlistColor.mutedText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity)
    }

    private var viewingInsights: some View {
        HStack(spacing: 10) {
            insight(
                title: "MOST ACTIVE MONTH",
                value: mostActiveMonth ?? "—",
                detail: mostActiveMonth == nil ? "No data yet" : "\(monthlyCounts.max() ?? 0) viewings"
            )
            insight(
                title: "AVERAGE / ACTIVE MONTH",
                value: String(format: "%.1f", averagePerActiveMonth),
                detail: "Movie viewings + episodes"
            )
        }
    }

    private func insight(title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 8, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(WatchlistColor.mutedText)
            Text(value)
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .foregroundStyle(WatchlistColor.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(detail)
                .font(.system(size: 9))
                .foregroundStyle(WatchlistColor.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))
    }

    private var monthlySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("MONTH BY MONTH")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(WatchlistColor.secondaryText)
            VStack(spacing: 12) {
                ForEach(1...12, id: \.self) { month in
                    HStack(spacing: 10) {
                        Text(monthSymbols[month - 1].capitalized)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .frame(width: 38, alignment: .leading)
                        GeometryReader { geometry in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(WatchlistColor.accent)
                                .frame(width: monthlyCounts[month - 1] == 0 ? 0 : max(5, geometry.size.width * CGFloat(monthlyCounts[month - 1]) / CGFloat(maxMonthlyCount)), height: 7)
                                .frame(maxHeight: .infinity, alignment: .center)
                        }
                        .frame(height: 12)
                        Text(String(monthlyCounts[month - 1]))
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(WatchlistColor.primaryText)
                            .monospacedDigit()
                            .frame(width: 24, alignment: .trailing)
                    }
                }
            }
            .padding(16)
            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15))
        }
    }

    private var topSeriessSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("MEST SERIEVISNINGAR")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(WatchlistColor.secondaryText)
            if topSeriess.isEmpty {
                Text("No series viewings recorded this year.")
                    .font(.system(size: 11))
                    .foregroundStyle(WatchlistColor.mutedText)
            } else {
                VStack(spacing: 0) {
                    ForEach(topSeriess) { series in
                        HStack(spacing: 12) {
                            Text(String(format: "%02d", (topSeriess.firstIndex(where: { $0.id == series.id }) ?? 0) + 1))
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(WatchlistColor.accent)
                            Text(series.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(WatchlistColor.primaryText)
                                .lineLimit(1)
                            Spacer()
                            Text("\(series.count) viewings")
                                .font(.system(size: 10))
                                .foregroundStyle(WatchlistColor.secondaryText)
                        }
                        .padding(.vertical, 12)
                        if series.id != topSeriess.last?.id {
                            Rectangle().fill(WatchlistColor.hairline).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15))
            }
        }
    }

    private var topMoviesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("MOST WATCHED MOVIES")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(WatchlistColor.secondaryText)
            if topMovies.isEmpty {
                Text("No movie viewings recorded this year.")
                    .font(.system(size: 11))
                    .foregroundStyle(WatchlistColor.mutedText)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(topMovies.enumerated()), id: \.element.id) { index, movie in
                        HStack(spacing: 12) {
                            Text(String(format: "%02d", index + 1))
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(WatchlistColor.accent)
                            Text(movie.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(WatchlistColor.primaryText)
                                .lineLimit(1)
                            Spacer()
                            Text("\(movie.count) times")
                                .font(.system(size: 10))
                                .foregroundStyle(WatchlistColor.secondaryText)
                        }
                        .padding(.vertical, 12)
                        if movie.id != topMovies.last?.id {
                            Rectangle().fill(WatchlistColor.hairline).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15))
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(WatchlistColor.accent)
            Text("No statistics yet")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText)
            Text("As you record movie viewings and watched episodes, your yearly overview will take shape here.")
                .font(.system(size: 12))
                .foregroundStyle(WatchlistColor.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }
}
