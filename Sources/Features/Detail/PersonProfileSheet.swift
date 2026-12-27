import SwiftUI
import NukeUI
import Nuke

struct PersonProfileSheet: View {
    let member: TMDBCastMember

    @Environment(\.dismiss) private var dismiss
    @State private var details: TMDBPersonDetails?
    @State private var credits: [TMDBPersonCredit] = []
    @State private var isLoading = false
    @State private var loadError: String?

    private var sortedCredits: [TMDBPersonCredit] {
        var seen = Set<String>()
        return credits
            .filter {
                ($0.mediaType == "movie" || $0.mediaType == "tv") &&
                seen.insert($0.identity).inserted
            }
            .sorted {
                let lhs = $0.displayYear ?? ""
                let rhs = $1.displayYear ?? ""
                if lhs != rhs { return lhs > rhs }
                return $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending
            }
    }

    var body: some View {
        let creditsForDisplay = sortedCredits
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    profileHeader
                    if isLoading {
                        ProgressView().tint(WatchlistColor.accent)
                            .frame(maxWidth: .infinity).padding(.vertical, 30)
                    } else if let loadError {
                        Text(loadError)
                            .font(.system(size: 12))
                            .foregroundStyle(WatchlistColor.secondaryText)
                        Button("Try Again") { Task { await loadProfile() } }
                            .foregroundStyle(WatchlistColor.accent)
                    } else {
                        if let biography = details?.biography, !biography.isEmpty {
                            VStack(alignment: .leading, spacing: 9) {
                                sectionLabel("BIOGRAPHY")
                                Text(biography)
                                    .font(.system(size: 13))
                                    .foregroundStyle(WatchlistColor.secondaryText)
                                    .lineSpacing(4)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if let details {
                            HStack(spacing: 12) {
                                if let birthday = details.birthday, !birthday.isEmpty {
                                    infoPill("Born", value: birthday)
                                }
                                if let place = details.placeOfBirth, !place.isEmpty {
                                    infoPill("Place of birth", value: place)
                                }
                            }
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                sectionLabel("FILMOGRAPHY")
                                Spacer()
                                Text("\(creditsForDisplay.count) titlar")
                                    .font(.system(size: 10))
                                    .foregroundStyle(WatchlistColor.mutedText)
                            }
                            if creditsForDisplay.isEmpty {
                                Text("No filmography is available.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(WatchlistColor.secondaryText)
                            } else {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 105), spacing: 12)], alignment: .leading, spacing: 15) {
                                    ForEach(creditsForDisplay, id: \.identity) { credit in
                                        creditTile(credit)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(WatchlistColor.background.ignoresSafeArea())
            .navigationTitle(member.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(WatchlistColor.accent)
                }
            }
            .task { await loadProfile() }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var profileHeader: some View {
        HStack(alignment: .top, spacing: 16) {
            Group {
                if let url = details?.profileURL ?? member.profileURL {
                    LazyImage(url: url) { state in
                        if let image = state.image {
                            image.resizable().scaledToFill()
                        } else if state.error != nil {
                            artworkLoadFailurePlaceholder
                        } else {
                            portraitPlaceholder
                        }
                    }
                    .processors([ImageProcessors.Resize(size: CGSize(width: 336, height: 426), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
                } else {
                    portraitPlaceholder
                }
            }
            .frame(width: 112, height: 142)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 7) {
                Text(details?.name ?? member.name)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(WatchlistColor.primaryText)
                Text(member.character.isEmpty ? "Medverkande" : member.character)
                    .font(.system(size: 12))
                    .foregroundStyle(WatchlistColor.accent)
                            }
            Spacer(minLength: 0)
        }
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

    private var portraitPlaceholder: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(WatchlistColor.surfaceElevated)
            .overlay {
                Image(systemName: "person.crop.rectangle")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(WatchlistColor.mutedText)
            }
    }

    private func creditTile(_ credit: TMDBPersonCredit) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Group {
                if let url = credit.posterURL {
                    LazyImage(url: url) { state in
                        if let image = state.image { image.resizable().scaledToFill() }
                        else if state.error != nil { artworkLoadFailurePlaceholder }
                        else { posterPlaceholder }
                    }
                    .processors([ImageProcessors.Resize(size: CGSize(width: 330, height: 435), contentMode: .aspectFill)])
            .onDisappear(.lowerPriority)
                } else { posterPlaceholder }
            }
            .frame(height: 145)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            Text(credit.displayTitle)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(WatchlistColor.primaryText)
                .lineLimit(2)
            HStack(spacing: 4) {
                Text(credit.mediaType == "tv" ? "TV Show" : "Movie")
                if let year = credit.displayYear { Text("· \(year)") }
            }
            .font(.system(size: 9))
            .foregroundStyle(WatchlistColor.mutedText)
            if let character = credit.character, !character.isEmpty {
                Text(character)
                    .font(.system(size: 9))
                    .foregroundStyle(WatchlistColor.secondaryText)
                    .lineLimit(2)
            }
        }
    }

    private var posterPlaceholder: some View {
        RoundedRectangle(cornerRadius: 9)
            .fill(WatchlistColor.surfaceElevated)
            .overlay { Image(systemName: "film").foregroundStyle(WatchlistColor.mutedText) }
    }

    private func sectionLabel(_ value: String) -> some View {
        Text(value).font(.system(size: 9, weight: .bold)).tracking(1.6)
            .foregroundStyle(WatchlistColor.accent)
    }

    private func infoPill(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased()).font(.system(size: 8, weight: .bold)).foregroundStyle(WatchlistColor.mutedText)
            Text(value).font(.system(size: 10, weight: .medium)).foregroundStyle(WatchlistColor.primaryText)
        }
        .padding(10)
        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    @MainActor
    private func loadProfile() async {
        // Prevent the initial task and a retry tap from starting duplicate requests.
        guard !isLoading else { return }
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            let client = TMDBConfiguration.makeClient()
            async let person = client.personDetails(id: member.id)
            async let filmography = client.personCombinedCredits(id: member.id)
            let (loadedDetails, loadedCredits) = try await (person, filmography)
            details = loadedDetails
            credits = loadedCredits.cast
        } catch {
            guard !Task.isCancelled else { return }
            loadError = "The person's profile could not be loaded. Check your connection and try again."
        }
    }
}
