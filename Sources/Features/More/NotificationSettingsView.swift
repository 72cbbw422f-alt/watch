import SwiftUI
import UserNotifications
import SwiftData
import UIKit

struct NotificationSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @AppStorage(WatchlistNotificationPreferences.masterKey) private var notificationsEnabled = true
    @AppStorage(WatchlistNotificationPreferences.moviesKey) private var moviePremieres = true
    @AppStorage(WatchlistNotificationPreferences.episodesKey) private var newEpisodes = true
    @AppStorage(WatchlistNotificationPreferences.seasonsKey) private var newSeasons = true
    @AppStorage(WatchlistNotificationPreferences.streamingKey) private var streamingAvailability = false
    @AppStorage(WatchlistNotificationPreferences.soundKey) private var soundEnabled = true
    @AppStorage(WatchlistNotificationPreferences.hourKey) private var notificationHour = 9
    @AppStorage(WatchlistNotificationPreferences.minuteKey) private var notificationMinute = 0

    @State private var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @State private var isRequestingPermission = false
    @State private var isSynchronizing = false
    @State private var feedback: String?
    @State private var feedbackIsError = false

    private var notificationTime: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(
                    from: DateComponents(hour: notificationHour, minute: notificationMinute)
                ) ?? .now
            },
            set: {
                let components = Calendar.current.dateComponents([.hour, .minute], from: $0)
                notificationHour = components.hour ?? 9
                notificationMinute = components.minute ?? 0
            }
        )
    }

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("HÅLL DIG UPPDATERAD")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.8)
                            .foregroundStyle(WatchlistColor.accent)
                        Text("Notiser")
                            .font(.system(size: 29, weight: .bold, design: .rounded))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Välj vad Watchlist ska hålla koll på. Notiser schemaläggs på enheten utifrån premiärdatum, avsnittsinformation och svenska streaminguppgifter från TMDB.")
                            .font(.system(size: 12))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .lineSpacing(3)
                    }

                    permissionCard

                    settingsGroup(title: "ALLMÄNT") {
                        settingRow(
                            title: "Aktivera notiser",
                            subtitle: "Slå på eller pausa alla Watchlist-notiser",
                            symbol: "bell.badge",
                            isOn: $notificationsEnabled
                        )
                    }

                    settingsGroup(title: "FILMER OCH SERIER") {
                        settingRow(
                            title: "Filmpremiärer",
                            subtitle: "När en bevakad film har premiär",
                            symbol: "film",
                            isOn: $moviePremieres
                        )
                        divider
                        settingRow(
                            title: "Nya avsnitt",
                            subtitle: "När nästa avsnitt i en serie släpps",
                            symbol: "play.rectangle",
                            isOn: $newEpisodes
                        )
                        divider
                        settingRow(
                            title: "Nya säsonger",
                            subtitle: "När en ny säsong börjar sändas",
                            symbol: "rectangle.stack",
                            isOn: $newSeasons
                        )
                        divider
                        settingRow(
                            title: "Streamingpremiärer",
                            subtitle: "När en bevakad titel blir tillgänglig på en ny tjänst i Sverige",
                            symbol: "play.tv",
                            isOn: $streamingAvailability
                        )
                    }

                    settingsGroup(title: "LEVERANS") {
                        HStack(spacing: 12) {
                            Image(systemName: "clock")
                                .font(.system(size: 16))
                                .foregroundStyle(WatchlistColor.accent)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Notistid")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(WatchlistColor.primaryText)
                                Text("Notiser levereras vid vald lokal tid")
                                    .font(.system(size: 10))
                                    .foregroundStyle(WatchlistColor.secondaryText)
                            }
                            Spacer()
                            DatePicker("Notistid", selection: notificationTime, displayedComponents: .hourAndMinute)
                                .labelsHidden()
                                .tint(WatchlistColor.accent)
                                .colorScheme(.dark)
                        }
                        divider
                        settingRow(
                            title: "Ljud",
                            subtitle: "Spela upp notisljud",
                            symbol: "speaker.wave.2",
                            isOn: $soundEnabled
                        )
                    }

                    Button(action: synchronize) {
                        HStack(spacing: 9) {
                            if isSynchronizing { ProgressView().tint(WatchlistColor.background) }
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text(isSynchronizing ? "Uppdaterar bevakningar…" : "Uppdatera bevakningar nu")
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

                    Text("Viktigt: iOS kan bara visa lokala notiser för datum som Watchlist redan känner till. Nya besked och ändrade premiärdatum upptäcks när du öppnar appen och Watchlist uppdaterar informationen. Automatisk bakgrundsuppdatering är ännu inte aktiverad.")
                        .font(.system(size: 10))
                        .foregroundStyle(WatchlistColor.mutedText)
                        .lineSpacing(3)
                }
                .padding(20)
            }
        }
        .navigationTitle("Notiser")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task { await refreshAuthorizationStatus() }
        .onChange(of: notificationsEnabled) { _, _ in synchronize() }
        .onChange(of: moviePremieres) { _, _ in synchronize() }
        .onChange(of: newEpisodes) { _, _ in synchronize() }
        .onChange(of: newSeasons) { _, _ in synchronize() }
        .onChange(of: streamingAvailability) { _, _ in synchronize() }
        .onChange(of: notificationHour) { _, _ in synchronize() }
        .onChange(of: notificationMinute) { _, _ in synchronize() }
        .onChange(of: soundEnabled) { _, _ in synchronize() }
    }

    private var permissionCard: some View {
        HStack(spacing: 12) {
            Image(systemName: authorizationStatus == .authorized || authorizationStatus == .provisional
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
                    Text("Aktivera")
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
                    Text("Inställningar")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WatchlistColor.accent)
                }
            }
        }
        .padding(14)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(WatchlistColor.hairline, lineWidth: 1))
    }

    private var permissionTitle: String {
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral: "Notiser är aktiverade"
        case .denied: "Notiser är blockerade"
        case .notDetermined: "Aktivera notiser"
        @unknown default: "Notisstatus okänd"
        }
    }

    private var permissionSubtitle: String {
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral: "Watchlist får skicka notiser till din iPhone."
        case .denied: "Tillåt notiser i iPhone-inställningarna."
        case .notDetermined: "Du väljer själv om Watchlist får skicka notiser."
        @unknown default: "Kontrollera notisbehörigheten i iPhone-inställningarna."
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
                    ? "Notiser är aktiverade. Uppdatera bevakningarna för att schemalägga kommande händelser."
                    : "Notisbehörighet nekades. Du kan ändra detta i iPhone-inställningarna."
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
        guard !isSynchronizing else { return }
        isSynchronizing = true
        Task {
            do {
                let result = try await WatchlistNotificationService.synchronize(in: modelContext, force: true)
                feedback = "Klart. \\(result.scheduled) kommande notiser schemalagda."
                feedbackIsError = false
            } catch {
                feedback = "Kunde inte uppdatera notiserna: \\(error.localizedDescription)"
                feedbackIsError = true
            }
            isSynchronizing = false
        }
    }
}
