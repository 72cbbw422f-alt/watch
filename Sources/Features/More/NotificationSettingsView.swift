import SwiftUI
import UserNotifications
import SwiftData
import UIKit

struct NotificationSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(WatchlistNotificationPreferences.masterKey) private var notificationsEnabled = true
    @AppStorage(WatchlistNotificationPreferences.moviesKey) private var moviePremieres = true
    @AppStorage(WatchlistNotificationPreferences.episodesKey) private var newEpisodes = true
    @AppStorage(WatchlistNotificationPreferences.seasonsKey) private var newSeasons = true
    @AppStorage(WatchlistNotificationPreferences.streamingKey) private var streamingAvailability = false
    @AppStorage(WatchlistNotificationPreferences.soundKey) private var soundEnabled = true

    @State private var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @State private var isRequestingPermission = false
    @State private var isSynchronizing = false
    @State private var needsResynchronization = false
    @State private var feedback: String?
    @State private var feedbackIsError = false

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("STAY UP TO DATE")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.8)
                            .foregroundStyle(WatchlistColor.accent)
                        Text("Notifications")
                            .font(.system(size: 29, weight: .bold, design: .rounded))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Choose what Watchlist should keep track of. Notifications follow release dates, new episodes and streaming availability from TMDB for your selected region.")
                            .font(.system(size: 12))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .lineSpacing(3)
                    }

                    permissionCard

                    settingsGroup(title: "GENERAL") {
                        settingRow(
                            title: "Enable Notifications",
                            subtitle: "Turn all Watchlist notifications on or pause them",
                            symbol: "bell.badge",
                            isOn: $notificationsEnabled
                        )
                    }

                    settingsGroup(title: "MOVIES & TV SHOWS") {
                        settingRow(
                            title: "Movie Releases",
                            subtitle: "When a movie on your list is released",
                            symbol: "film",
                            isOn: $moviePremieres
                        )
                        divider
                        settingRow(
                            title: "New Episodes",
                            subtitle: "When the next episode of a TV show is released",
                            symbol: "play.rectangle",
                            isOn: $newEpisodes
                        )
                        divider
                        settingRow(
                            title: "New Seasons",
                            subtitle: "When a new season begins",
                            symbol: "rectangle.stack",
                            isOn: $newSeasons
                        )
                        divider
                        settingRow(
                            title: "Streaming Releases",
                            subtitle: "When a title on your list becomes available on a new streaming service in your selected region",
                            symbol: "play.tv",
                            isOn: $streamingAvailability
                        )
                    }

                    settingsGroup(title: "DELIVERY") {
                        HStack(spacing: 11) {
                            Image(systemName: "calendar.badge.clock")
                                .font(.system(size: 15))
                                .foregroundStyle(WatchlistColor.accent)
                                .frame(width: 27)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Event-based notifications")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(WatchlistColor.primaryText)
                                Text("Premieres and episodes follow their respective release dates")
                                    .font(.system(size: 10))
                                    .foregroundStyle(WatchlistColor.secondaryText)
                            }
                        }
                        .padding(.vertical, 12)
                        divider
                        settingRow(
                            title: "Sound",
                            subtitle: "Play notification sounds",
                            symbol: "speaker.wave.2",
                            isOn: $soundEnabled
                        )
                    }

                    Button(action: synchronize) {
                        HStack(spacing: 9) {
                            if isSynchronizing { ProgressView().tint(WatchlistColor.background) }
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text(isSynchronizing ? "Updating reminders…" : "Update reminders now")
                        }
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(WatchlistColor.background)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(WatchlistColor.accent, in: RoundedRectangle(cornerRadius: 13))
                    }
                    .buttonStyle(.plain)
                    .disabled(isSynchronizing || authorizationStatus == .denied)

                    if let feedback {
                        Text(feedback)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(feedbackIsError ? .red : WatchlistColor.accent)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text("Important: iOS can only show local notifications for dates already known to Watchlist. New announcements and changed release dates are discovered when the app syncs its data. Automatic background refresh is not enabled yet.")
                        .font(.system(size: 10))
                        .foregroundStyle(WatchlistColor.mutedText)
                        .lineSpacing(3)
                }
                .padding(20)
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task { await refreshAuthorizationStatus() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await refreshAuthorizationStatus() }
        }
        .onChange(of: notificationsEnabled) { _, _ in synchronize() }
        .onChange(of: moviePremieres) { _, _ in synchronize() }
        .onChange(of: newEpisodes) { _, _ in synchronize() }
        .onChange(of: newSeasons) { _, _ in synchronize() }
        .onChange(of: streamingAvailability) { _, _ in synchronize() }
        .onChange(of: soundEnabled) { _, _ in synchronize() }
    }

    private var permissionCard: some View {
        HStack(spacing: 12) {
            Image(systemName: notificationsAreAuthorized
                  ? "bell.badge.fill" : "bell.slash")
                .font(.system(size: 20))
                .foregroundStyle(WatchlistColor.accent)
                .frame(width: 42, height: 42)
                .background(WatchlistColor.backgroundElevated, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(permissionTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WatchlistColor.primaryText)
                Text(permissionSubtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(WatchlistColor.secondaryText)
            }
            Spacer(minLength: 4)
            if authorizationStatus == .notDetermined {
                Button {
                    requestPermission()
                } label: {
                    Text("Enable")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(WatchlistColor.background)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(WatchlistColor.accent, in: Capsule())
                }
                .disabled(isRequestingPermission)
            } else if authorizationStatus == .denied {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("Settings")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WatchlistColor.accent)
                }
            }
        }
        .padding(14)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(WatchlistColor.hairline, lineWidth: 1))
    }

    private var notificationsAreAuthorized: Bool {
        authorizationStatus == .authorized ||
            authorizationStatus == .provisional ||
            authorizationStatus == .ephemeral
    }

    private var permissionTitle: String {
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral: "Notifications are enabled"
        case .denied: "Notifications are blocked"
        case .notDetermined: "Enable Notifications"
        @unknown default: "Unknown notification status"
        }
    }

    private var permissionSubtitle: String {
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral: "Watchlist can send notifications to your iPhone."
        case .denied: "Allow notifications in your iPhone Settings."
        case .notDetermined: "You decide whether Watchlist can send notifications."
        @unknown default: "Check notification permissions in iPhone Settings."
        }
    }

    private var divider: some View {
        Rectangle().fill(WatchlistColor.hairline).frame(height: 1)
    }

    private func settingsGroup<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .tracking(1.5)
                .foregroundStyle(WatchlistColor.mutedText)
            VStack(spacing: 0, content: content)
                .padding(.horizontal, 14)
                .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(WatchlistColor.hairline, lineWidth: 1))
        }
    }

    private func settingRow(
        title: String,
        subtitle: String,
        symbol: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(WatchlistColor.accent)
                .frame(width: 27)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WatchlistColor.primaryText)
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(WatchlistColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .tint(WatchlistColor.accent)
        }
        .padding(.vertical, 12)
    }

    private func refreshAuthorizationStatus() async {
        authorizationStatus = await WatchlistNotificationService.authorizationStatus()
    }

    private func requestPermission() {
        guard !isRequestingPermission else { return }
        isRequestingPermission = true
        Task {
            do {
                let granted = try await WatchlistNotificationService.requestPermission()
                await refreshAuthorizationStatus()
                notificationsEnabled = granted
                feedback = granted
                    ? "Notifications are enabled. Update reminders to schedule upcoming events."
                    : "Notification permission was denied. You can change this in iPhone Settings."
                feedbackIsError = !granted
                if granted { synchronize() }
            } catch {
                feedback = error.localizedDescription
                feedbackIsError = true
            }
            isRequestingPermission = false
        }
    }

    private func synchronize() {
        guard !isSynchronizing else {
            // A preference can change while TMDB requests are suspended. Queue
            // one final pass so the latest settings always win.
            needsResynchronization = true
            return
        }
        isSynchronizing = true
        Task {
            do {
                let result = try await WatchlistNotificationService.synchronize(in: modelContext, force: true)
                feedback = "Done. \(result.scheduled) upcoming notifications scheduled."
                feedbackIsError = false
            } catch {
                feedback = "Couldn’t update notifications: \(error.localizedDescription)"
                feedbackIsError = true
            }
            isSynchronizing = false
            if needsResynchronization {
                needsResynchronization = false
                synchronize()
            }
        }
    }
}
