import SwiftUI

enum DiscoveryMangaPreferences {
    static let storageKey = "watchlist.discovery.showManga"
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: storageKey) as? Bool ?? true
    }
}

enum DiscoveryCountryPreferences {
    static let storageKey = "watchlist.discovery.hiddenOriginCountries"
    static let defaultCodes = [
        "JP", "CN", "IN", "KR",
        "SA", "AE", "EG", "IQ", "JO", "LB", "MA", "QA",
        "KW", "OM", "BH", "YE", "SY", "TN", "DZ", "LY", "SD", "PS"
    ]

    static var hiddenCountryCodes: Set<String> {
        let stored = UserDefaults.standard.string(forKey: storageKey)
        let raw = stored ?? defaultCodes.joined(separator: ",")
        return Set(raw.split(separator: ",").map { String($0).uppercased() })
    }
}

struct DiscoveryCountrySettingsView: View {
    @AppStorage(DiscoveryCountryPreferences.storageKey)
    private var hiddenCountries = DiscoveryCountryPreferences.defaultCodes.joined(separator: ",")

    @AppStorage(DiscoveryMangaPreferences.storageKey)
    private var showManga = true

    private struct Country: Identifiable {
        let code: String
        let name: String
        var id: String { code }
    }

    private let countryGroups: [(String, [Country])] = [
        ("ÖSTASIEN", [
            Country(code: "JP", name: "Japan"),
            Country(code: "CN", name: "Kina"),
            Country(code: "KR", name: "Sydkorea"),
            Country(code: "HK", name: "Hongkong"),
            Country(code: "TW", name: "Taiwan")
        ]),
        ("SYDASIEN", [
            Country(code: "IN", name: "Indien"),
            Country(code: "PK", name: "Pakistan"),
            Country(code: "BD", name: "Bangladesh"),
            Country(code: "LK", name: "Sri Lanka")
        ]),
        ("MELLANÖSTERN", [
            Country(code: "SA", name: "Saudiarabien"),
            Country(code: "AE", name: "Förenade Arabemiraten"),
            Country(code: "IQ", name: "Irak"),
            Country(code: "IR", name: "Iran"),
            Country(code: "JO", name: "Jordanien"),
            Country(code: "LB", name: "Libanon"),
            Country(code: "IL", name: "Israel"),
            Country(code: "QA", name: "Qatar"),
            Country(code: "KW", name: "Kuwait"),
            Country(code: "OM", name: "Oman"),
            Country(code: "BH", name: "Bahrain"),
            Country(code: "YE", name: "Jemen"),
            Country(code: "SY", name: "Syrien"),
            Country(code: "PS", name: "Palestina")
        ]),
        ("NORD- OCH ÖSTAFRIKA", [
            Country(code: "EG", name: "Egypten"),
            Country(code: "MA", name: "Marocko"),
            Country(code: "DZ", name: "Algeriet"),
            Country(code: "TN", name: "Tunisien"),
            Country(code: "LY", name: "Libyen"),
            Country(code: "SD", name: "Sudan")
        ]),
        ("ÖVRIGA ASIEN", [
            Country(code: "TH", name: "Thailand"),
            Country(code: "ID", name: "Indonesien"),
            Country(code: "PH", name: "Filippinerna"),
            Country(code: "VN", name: "Vietnam")
        ])
    ]

    private var selectedCodes: Set<String> {
        Set(hiddenCountries.split(separator: ",").map { String($0).uppercased() })
    }

    var body: some View {
        ZStack {
            WatchlistColor.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("PERSONALISE YOUR FEED")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.8)
                            .foregroundStyle(WatchlistColor.accent)
                        Text("Content Filters")
                            .font(.system(size: 29, weight: .bold, design: .rounded))
                            .foregroundStyle(WatchlistColor.primaryText)
                        Text("Choose which countries of origin to hide from Discover. Filtering uses TMDB country codes, not audio languages.")
                            .font(.system(size: 12))
                            .foregroundStyle(WatchlistColor.secondaryText)
                            .lineSpacing(3)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("CONTENT TYPE")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.5)
                            .foregroundStyle(WatchlistColor.mutedText)
                        HStack(spacing: 12) {
                            Image(systemName: "book.closed")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(WatchlistColor.accent)
                                .frame(width: 38, height: 38)
                                .background(WatchlistColor.backgroundElevated, in: RoundedRectangle(cornerRadius: 11))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Show manga in Discover")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(WatchlistColor.primaryText)
                                Text("Popular manga titles from AniList")
                                    .font(.system(size: 10))
                                    .foregroundStyle(WatchlistColor.secondaryText)
                            }
                            Spacer()
                            Toggle("Show manga", isOn: $showManga)
                                .labelsHidden()
                                .tint(WatchlistColor.accent)
                        }
                        .padding(14)
                        .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))
                    }

                    HStack {
                        Label("\(selectedCodes.count) countries hidden", systemImage: "eye.slash")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(WatchlistColor.accent)
                        Spacer()
                        Button("Reset") {
                            hiddenCountries = ""
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WatchlistColor.secondaryText)
                    }
                    .padding(14)
                    .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 13))

                    ForEach(countryGroups.indices, id: \.self) { groupIndex in
                        let group = countryGroups[groupIndex]
                        VStack(alignment: .leading, spacing: 9) {
                            Text(group.0)
                                .font(.system(size: 9, weight: .bold))
                                .tracking(1.5)
                                .foregroundStyle(WatchlistColor.mutedText)
                            VStack(spacing: 0) {
                                ForEach(group.1) { country in
                                    HStack(spacing: 12) {
                                        Text(country.name)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(WatchlistColor.primaryText)
                                        Spacer()
                                        Toggle(country.name, isOn: Binding(
                                            get: { selectedCodes.contains(country.code) },
                                            set: { enabled in
                                                var codes = selectedCodes
                                                if enabled { codes.insert(country.code) }
                                                else { codes.remove(country.code) }
                                                hiddenCountries = codes.sorted().joined(separator: ",")
                                            }
                                        ))
                                        .labelsHidden()
                                        .tint(WatchlistColor.accent)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)
                                }
                            }
                            .background(WatchlistColor.surface, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(WatchlistColor.hairline, lineWidth: 1))
                        }
                    }

                    Text("Note: this filter uses the country of origin supplied by TMDB. Titles without country information are not hidden automatically. If a title has multiple countries of origin, it is hidden when any of those countries is selected.")
                        .font(.system(size: 10))
                        .foregroundStyle(WatchlistColor.mutedText)
                        .lineSpacing(3)
                }
                .padding(20)
            }
        }
        .navigationTitle("Content Filters")
        .navigationBarTitleDisplayMode(.inline)
    }
}
