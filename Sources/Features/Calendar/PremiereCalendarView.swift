import SwiftUI
import SwiftData
import NukeUI
import Nuke

struct PremiereCalendarView: View {
    @State private var events: [PremiereEvent] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var reminderError: String?
    @State private var selectedReminderEvent: PremiereEvent?
    @State private var showReminderOptions = false
    @State private var loadRequestID = UUID()
    @State private var calendarMode = CalendarMode.agenda
    @State private var displayedMonth = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var selectedDate = Calendar.current.startOfDay(for: .now)
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query private var savedReminders: [PremiereReminder]

    private var groupedEvents: [(date: Date, events: [PremiereEvent])] {
        let groups = Dictionary(grouping: events) { Calendar.current.startOfDay(for: $0.date) }
        return groups.keys.sorted().map { date in
            (date, groups[date, default: []].sorted { $0.item.title < $1.item.title })
        }
    }

    private enum CalendarMode: String, CaseIterable {
        case agenda = "Agenda"
        case month = "Month"
    }

    private let weekdaySymbols = ["M", "T", "W", "T", "F", "S", "S"]

    private var monthDays: [Date?] {
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: .month, for: displayedMonth),
              let dayRange = calendar.range(of: .day, in: .month, for: displayedMonth) else { return [] }
        let weekday = calendar.component(.weekday, from: interval.start)
        let leadingSpaces = (weekday + 5) % 7
        return Array(repeating: nil, count: leadingSpaces) +
            dayRange.compactMap { day -> Date? in calendar.date(byAdding: .day, value: day - 1, to: interval.start) }
                .map { Optional($0) }
    }

    private var selectedDayEvents: [PremiereEvent] {
        events.filter { Calendar.current.isDate($0.date, inSameDayAs: selectedDate) }
            .sorted { $0.item.title < $1.item.title }
    }

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            Group {
                if isLoading && events.isEmpty {
                    ProgressView("Loading premieres…").tint(WatchlistColor.accent)
                } else if let errorMessage, events.isEmpty {
                    emptyState(title: "Could not load premieres", message: errorMessage, symbol: "wifi.exclamationmark")
                } else if events.isEmpty {
                    emptyState(title: "No upcoming dates", message: "TMDB has no upcoming Swedish release dates to show right now.", symbol: "calendar")
                } else {
                    VStack(spacing: 12) {
                        Picker("Calendar view", selection: $calendarMode) {
                            ForEach(CalendarMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 16)

                        if calendarMode == .month {
                            monthCalendar
                            Divider().overlay(WatchlistColor.hairline)
                            selectedDayContent
                        } else {
                            agendaContent
                        }
                    }
                }
            }
        }
        .navigationTitle("Premiere Calendar")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink {
                    SavedPremiereRemindersView()
                } label: {
                    Image(systemName: "bell")
                        .foregroundStyle(WatchlistColor.accent)
                }
                .accessibilityLabel("My reminders")
                Button { Task { await loadEvents() } } label: {
                    Image(systemName: "arrow.clockwise").foregroundStyle(WatchlistColor.secondaryText)
                }
                .accessibilityLabel("Refresh premieres")
            }
        }
        .task { await loadEvents() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await loadEvents() }
        }
        .alert("Could Not Manage Reminder", isPresented: Binding(
            get: { reminderError != nil },
            set: { if !$0 { reminderError = nil } }
        )) {
            Button("OK", role: .cancel) { reminderError = nil }
        } message: {
            Text(reminderError ?? "An unexpected error occurred.")
        }
        .confirmationDialog(
            "Remind Me",
            isPresented: $showReminderOptions,
            titleVisibility: .visible
        ) {
            if let event = selectedReminderEvent {
                Button("One week before") { Task { await addReminder(for: event, leadDays: 7) } }
                    .disabled(!canScheduleReminder(for: event, leadDays: 7))
                Button("One day before") { Task { await addReminder(for: event, leadDays: 1) } }
                    .disabled(!canScheduleReminder(for: event, leadDays: 1))
                Button("Same day") { Task { await addReminder(for: event, leadDays: 0) } }
                    .disabled(!canScheduleReminder(for: event, leadDays: 0))
                if let saved = savedReminders.first(where: { $0.stableID == event.item.stableID }) {
                    Button("Remove reminder", role: .destructive) { removeReminder(saved) }
                }
            }
            Button("Cancel", role: .cancel) { selectedReminderEvent = nil }
        } message: {
            Text(selectedReminderEvent?.item.title ?? "Choose when you want to be reminded about this premiere.")
        }
    }

    private var monthCalendar: some View {
        VStack(spacing: 14) {
            HStack {
                Button {
                    shiftDisplayedMonth(by: -1)
                } label: { Image(systemName: "chevron.left") }
                Spacer()
                Text(displayedMonth.formatted(.dateTime.locale(Locale(identifier: "en_US")).month(.wide).year()).capitalized)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(WatchlistColor.primaryText)
                Spacer()
                Button {
                    shiftDisplayedMonth(by: 1)
                } label: { Image(systemName: "chevron.right") }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(WatchlistColor.accent)
            .padding(.horizontal, 8)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 8) {
                ForEach(weekdaySymbols.indices, id: \.self) { index in
                    Text(weekdaySymbols[index])
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(WatchlistColor.mutedText)
                        .frame(maxWidth: .infinity)
                }
                ForEach(Array(monthDays.enumerated()), id: \.offset) { entry in
                    if let date = entry.element {
                        let hasEvents = events.contains { Calendar.current.isDate($0.date, inSameDayAs: date) }
                        let isSelected = Calendar.current.isDate(date, inSameDayAs: selectedDate)
                        Button { selectedDate = date } label: {
                            VStack(spacing: 4) {
                                Text(date.formatted(.dateTime.day()))
                                    .font(.system(size: 12, weight: isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? WatchlistColor.background : WatchlistColor.primaryText)
                                Circle()
                                    .fill(hasEvents ? (isSelected ? WatchlistColor.background : WatchlistColor.accent) : .clear)
                                    .frame(width: 4, height: 4)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(isSelected ? WatchlistColor.accent : .clear, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .opacity(hasEvents ? 1 : 0.68)
                        .accessibilityLabel(date.formatted(date: .complete, time: .omitted) + (hasEvents ? ", premieres" : ", no premieres"))
                    } else {
                        Color.clear.frame(height: 34)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    private func shiftDisplayedMonth(by offset: Int) {
        guard let month = Calendar.current.date(byAdding: .month, value: offset, to: displayedMonth),
              let interval = Calendar.current.dateInterval(of: .month, for: month) else { return }

        displayedMonth = interval.start
        selectedDate = events
            .filter { $0.date >= interval.start && $0.date < interval.end }
            .map(\.date)
            .sorted()
            .first
            .map { Calendar.current.startOfDay(for: $0) } ?? interval.start
    }

    private var selectedDayContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(selectedDate.formatted(.dateTime.locale(Locale(identifier: "en_US")).weekday(.wide).day().month(.wide)).capitalized)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText)
                .padding(.horizontal, 16)
            if selectedDayEvents.isEmpty {
                Text("No premieres on this day.")
                    .font(.system(size: 12))
                    .foregroundStyle(WatchlistColor.mutedText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(selectedDayEvents) { event in eventRow(event) }
                    }
                    .padding(.horizontal, 12)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var agendaContent: some View {
        List {
            ForEach(groupedEvents, id: \.date) { group in
                Section {
                    ForEach(group.events) { event in eventRow(event) }
                } header: {
                    Text(group.date.formatted(.dateTime.locale(Locale(identifier: "en_US")).weekday(.wide).day().month(.wide)).uppercased())
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(WatchlistColor.accent)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .listStyle(.insetGrouped)
    }

    private func eventRow(_ event: PremiereEvent) -> some View {
        HStack(spacing: 8) {
            NavigationLink {
                MediaDetailView(item: event.item)
            } label: {
                PremiereCalendarRow(event: event)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens title details")
            Button {
                selectedReminderEvent = event
                showReminderOptions = true
            } label: {
                Image(systemName: savedReminders.contains(where: { $0.stableID == event.item.stableID }) ? "bell.badge.fill" : "bell")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(WatchlistColor.accent)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reminder for \(event.item.title)")
        }
        .padding(.horizontal, 8)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    @MainActor
    private func loadEvents() async {
        let requestID = UUID()
        loadRequestID = requestID

        guard TMDBConfiguration.isConfigured else {
            errorMessage = "Add your TMDB token to view release dates."
            isLoading = false
            return
        }

        isLoading = true
        errorMessage = nil
        defer {
            if loadRequestID == requestID {
                isLoading = false
            }
        }

        do {
            // Resolve the client at request time so a token saved after this view was created is picked up.
            let client = TMDBConfiguration.makeClient()
            async let movies = client.upcomingMovies()
            async let digital = client.upcomingDigitalMovies()
            async let television = client.upcomingTelevisionPremieres()
            let fetched = try await (movies, digital, television)
            // A manual refresh can overlap the initial task. Only the newest
            // request may publish results or reconcile saved reminder dates.
            guard loadRequestID == requestID, !Task.isCancelled else { return }
            let today = Calendar.current.startOfDay(for: .now)

            let movieEvents: [PremiereEvent] = fetched.0.compactMap { item in
                PremiereEvent(item: item, category: .cinema)
            }
            let digitalEvents: [PremiereEvent] = fetched.1.compactMap { item in
                PremiereEvent(item: item, category: .digital)
            }
            let televisionEvents: [PremiereEvent] = fetched.2.compactMap { item in
                PremiereEvent(item: item, category: .series)
            }
            let datedEvents = movieEvents + digitalEvents + televisionEvents
            events = datedEvents
                .filter { event in event.date >= today }
                .sorted { first, second in first.date < second.date }
            if !events.contains(where: { Calendar.current.isDate($0.date, inSameDayAs: selectedDate) }),
               let firstEvent = events.first {
                selectedDate = Calendar.current.startOfDay(for: firstEvent.date)
                displayedMonth = Calendar.current.dateInterval(of: .month, for: firstEvent.date)?.start ?? firstEvent.date
            }
            await reconcileReminderDates(for: requestID)
        } catch {
            guard loadRequestID == requestID, !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func reconcileReminderDates(for requestID: UUID) async {
        for reminder in savedReminders {
            // A newer manual refresh may start while a notification request is
            // suspended. Stop the older reconciliation before it edits more dates.
            guard loadRequestID == requestID, !Task.isCancelled else { return }

            if let matchingEvent = events.first(where: { $0.item.stableID == reminder.stableID }),
               !Calendar.current.isDate(matchingEvent.date, inSameDayAs: reminder.premiereDate) {
                let previousDate = reminder.premiereDate
                reminder.premiereDate = matchingEvent.date
                do {
                    // Persist the new date before replacing the pending notification.
                    try modelContext.save()
                } catch {
                    reminder.premiereDate = previousDate
                    reminderError = "The date for \(reminder.title) could not be saved: \(error.localizedDescription)"
                    continue
                }
            }

            // Always rebuild the local request, even when the premiere date is
            // unchanged. A previous scheduling attempt may have failed (for
            // example before permission was granted), leaving a saved reminder
            // in SwiftData but no pending notification in iOS.
            do {
                _ = try await PremiereNotificationService.scheduleIfAuthorized(reminder)
            } catch {
                reminderError = "The reminder for \(reminder.title) could not be scheduled: \(error.localizedDescription)"
            }
        }
    }

    private func canScheduleReminder(for event: PremiereEvent, leadDays: Int) -> Bool {
        (try? PremiereNotificationSchedule.scheduledDate(
            premiereDate: event.date,
            leadDays: leadDays,
            now: .now,
            calendar: .current
        )) != nil
    }

    @MainActor
    private func addReminder(for event: PremiereEvent, leadDays: Int) async {
        guard canScheduleReminder(for: event, leadDays: leadDays) else {
            reminderError = PremiereNotificationError.reminderTooLate.localizedDescription
            return
        }
        let reminder = PremiereReminder(item: event.item, premiereDate: event.date, leadDays: leadDays)
        if let existing = savedReminders.first(where: { $0.stableID == event.item.stableID }) {
            let previousDate = existing.premiereDate
            let previousLeadDays = existing.leadDays
            let previousTitle = existing.title
            let previousTMDBID = existing.tmdbID
            let previousMediaKind = existing.mediaKind

            existing.premiereDate = event.date
            existing.leadDays = leadDays
            existing.title = event.item.title
            existing.tmdbID = event.item.id
            existing.mediaKind = event.item.kind.rawValue

            do {
                try modelContext.save()
            } catch {
                existing.premiereDate = previousDate
                existing.leadDays = previousLeadDays
                existing.title = previousTitle
                existing.tmdbID = previousTMDBID
                existing.mediaKind = previousMediaKind
                reminderError = "The reminder could not be saved: \(error.localizedDescription)"
                return
            }

            do {
                try await PremiereNotificationService.schedule(existing)
            } catch {
                reminderError = "The reminder was saved, but its notification could not be scheduled: \(error.localizedDescription)"
            }
        } else {
            modelContext.insert(reminder)
            do {
                try modelContext.save()
            } catch {
                modelContext.delete(reminder)
                reminderError = "The reminder could not be saved: \(error.localizedDescription)"
                return
            }

            do {
                try await PremiereNotificationService.schedule(reminder)
            } catch {
                reminderError = "The reminder was saved, but its notification could not be scheduled: \(error.localizedDescription)"
            }
        }
    }

    private func removeReminder(_ reminder: PremiereReminder) {
        modelContext.delete(reminder)
        do {
            try modelContext.save()
            PremiereNotificationService.cancel(reminder)
        } catch {
            // Restore only the reminder in memory. Do not retry a context-wide save.
            modelContext.insert(reminder)
            reminderError = error.localizedDescription
        }
    }

    private func emptyState(title: String, message: String, symbol: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(WatchlistColor.accent)
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(WatchlistColor.secondaryText)
                .multilineTextAlignment(.center)
            if !TMDBConfiguration.isConfigured {
                Text("Configure TMDB in the app build settings.")
                    .font(.system(size: 10))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
        }
        .padding(32)
    }
}

private enum PremiereCategory: String {
    case cinema
    case digital
    case series

    var title: String {
        switch self {
        case .cinema: "Theaters"
        case .digital: "Digital"
        case .series: "TV show"
        }
    }
}

enum PremiereCalendarDate {
    /// TMDB premiere values are date-only strings. Parse in UTC and require an
    /// exact round trip so invalid dates cannot roll into the following month.
    static func parse(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let date = formatter.date(from: value),
              formatter.string(from: date) == value else { return nil }
        return date
    }
}

private struct PremiereEvent: Identifiable {
    let item: MediaItem
    let date: Date
    let category: PremiereCategory

    var id: String { item.stableID + "-" + category.rawValue }

    init?(item: MediaItem, category: PremiereCategory = .cinema) {
        self.category = category
        guard
            let rawDate = item.releaseDate,
            let parsedDate = PremiereCalendarDate.parse(rawDate)
        else { return nil }
        self.item = item
        date = parsedDate
    }
}

private struct PremiereCalendarRow: View {
    let event: PremiereEvent

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(event.date.formatted(.dateTime.locale(Locale(identifier: "en_US")).month(.abbreviated)).uppercased())
                    .font(.system(size: 8, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(WatchlistColor.accent)
                Text(event.date.formatted(.dateTime.day()))
                    .font(.system(size: 23, weight: .semibold, design: .rounded))
                    .foregroundStyle(WatchlistColor.primaryText)
            }
            .frame(width: 42)

            Group {
                if let url = event.item.posterURL {
                    LazyImage(url: url) { state in
                        if let image = state.image {
                            image.resizable().scaledToFill()
                        } else if state.error != nil {
                            artworkLoadFailurePlaceholder
                        } else {
                            posterPlaceholder
                        }
                    }
                    .processors([ImageProcessors.Resize(size: CGSize(width: 126, height: 180), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
                } else {
                    posterPlaceholder
                }
            }
            .frame(width: 42, height: 60)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                Text(event.item.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WatchlistColor.primaryText)
                    .lineLimit(2)
                Text("\(event.item.kind.displayName.uppercased()) · \(event.category.title.uppercased())")
                    .font(.system(size: 8, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(WatchlistColor.mutedText)
                if event.item.voteAverage > 0 {
                    Label(String(format: "%.1f", event.item.voteAverage), systemImage: "star.fill")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(WatchlistColor.secondaryText)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
    }

    private var artworkLoadFailurePlaceholder: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 16, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }

    private var posterPlaceholder: some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: event.item.kind == .movie ? "film" : "tv")
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }
}


private struct SavedPremiereRemindersView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PremiereReminder.premiereDate, order: .forward) private var reminders: [PremiereReminder]
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            if reminders.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "bell")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(WatchlistColor.accent)
                    Text("No saved reminders")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(WatchlistColor.primaryText)
                    Text("Add reminders from the premiere calendar.")
                        .font(.system(size: 12))
                        .foregroundStyle(WatchlistColor.secondaryText)
                }
                .padding(32)
            } else {
                List {
                    ForEach(reminders, id: \.stableID) { reminder in
                        HStack(spacing: 12) {
                            Image(systemName: reminder.mediaKind == MediaKind.movie.rawValue ? "film" : "tv")
                                .foregroundStyle(WatchlistColor.accent)
                                .frame(width: 38, height: 44)
                                .background(WatchlistColor.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
                            VStack(alignment: .leading, spacing: 5) {
                                Text(reminder.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(WatchlistColor.primaryText)
                                    .lineLimit(2)
                                Text(reminder.mediaKind == MediaKind.movie.rawValue ? "MOVIE" : "TV SHOW")
                                    .font(.system(size: 8, weight: .bold))
                                    .tracking(1)
                                    .foregroundStyle(WatchlistColor.mutedText)
                                Text(reminder.leadDescription)
                                    .font(.system(size: 10))
                                    .foregroundStyle(WatchlistColor.secondaryText)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 4) {
                                Text(reminder.premiereDate.formatted(.dateTime.locale(Locale(identifier: "en_US")).day()))
                                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                                    .foregroundStyle(WatchlistColor.primaryText)
                                Text(reminder.premiereDate.formatted(.dateTime.locale(Locale(identifier: "en_US")).month(.abbreviated)).uppercased())
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(WatchlistColor.accent)
                            }
                        }
                        .padding(.vertical, 5)
                        .listRowBackground(WatchlistColor.surface)
                        .listRowSeparatorTint(WatchlistColor.hairline)
                        .swipeActions {
                            Button(role: .destructive) { remove(reminder) } label: {
                                Label("Remove", systemImage: "trash")
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle("My reminders")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .alert("Could Not Remove Reminder", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "An unexpected error occurred.")
        }
    }

    private func remove(_ reminder: PremiereReminder) {
        modelContext.delete(reminder)
        do {
            try modelContext.save()
            PremiereNotificationService.cancel(reminder)
        } catch {
            modelContext.insert(reminder)
            errorMessage = error.localizedDescription
        }
    }
}
