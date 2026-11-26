#if DEBUG
import Foundation
import UIKit

/// A signed-in app on made-up data, for checking layouts in the Simulator
/// without an account. Debug builds only, and only when launched with
/// `-slatePreview 1`. Other launch arguments pick the state to show:
/// `-slateTab discover|lists|profile`, `-slateShelf all|watching|watched`,
/// `-slateCount <n>` (library size), `-slateSheet filters`,
/// `-slateFormat movie|tv`, `-slateMoveShelf <index>` (move the shelf selector
/// after a moment), `-slateSlowLiquid <factor>` (slow the selector down) and
/// `-slateTaste empty` (the profile of a brand-new account).
enum SlatePreview {
    private static var defaults: UserDefaults { .standard }

    static let isOn = defaults.bool(forKey: "slatePreview")
    static var tab: String? { isOn ? defaults.string(forKey: "slateTab") : nil }
    static var shelf: String? { isOn ? defaults.string(forKey: "slateShelf") : nil }
    static var sheet: String? { isOn ? defaults.string(forKey: "slateSheet") : nil }
    static var format: String? { isOn ? defaults.string(forKey: "slateFormat") : nil }
    static var view: String? { isOn ? defaults.string(forKey: "slateView") : nil }
    /// `-slatePerf tabs|scroll|space`: run a scripted interaction and print
    /// the frames it dropped (see `HitchMonitor`).
    static var perf: String? { isOn ? defaults.string(forKey: "slatePerf") : nil }
    /// `-slateOpen <n>`: open the card of the shelf's nth title after launch.
    static var open: Int? { isOn && defaults.object(forKey: "slateOpen") != nil ? defaults.integer(forKey: "slateOpen") : nil }
    static var query: String? { isOn ? defaults.string(forKey: "slateQuery") : nil }
    static var moveShelf: Int? {
        isOn && defaults.object(forKey: "slateMoveShelf") != nil ? defaults.integer(forKey: "slateMoveShelf") : nil
    }
    static let liquidSlowdown: Double = {
        let value = defaults.double(forKey: "slateSlowLiquid")
        return isOn && value > 1 ? value : 1
    }()

    static let profile = SlateProfile(
        id: "preview",
        username: "preview",
        displayName: "Preview Person",
        avatarUrl: nil,
        isPublic: true,
        createdAt: "2026-01-01T00:00:00Z",
        updatedAt: "2026-01-01T00:00:00Z"
    )

    private static let posters = [
        "1pdfLvkbY9ohJlCjQH2CZjjYVvJ", "pPHpeI2X1qEd1CS1SeyrdhZ4qnT", "lqoMzCcZYEFK729d6qzt349fB4o",
        "7O4iVfOMQmdCSxhOg1WnzG1AgYT", "dmo6TYuuJgaYinXBPjrgG9mB5od", "k3waqVXSnvCZWfJYNtdamTgTtTA",
        "c15BtJxCXMrISLVmysdsnZUPQft", "kCGlIMHnOm8JPXq3rXM6c5wMxcT", "zYqVTiHK5ZajYcNzAW7qWte5NWS",
        "8Gxv8gSFCU0XGDykEGv7zR1n2ua", "vYEyxF1UT779RiEalpMjUT6kfdf", "3bhkrj58Vtu7enYsRolD1fZdja1",
        "gbSaK9v1CbcYH1ISgbM7XObD2dW", "sWgBv7LV2PRoQgkxwlibdGXKz1S", "dnpatlJrEPiDSn5fzgzvxtiSnMo",
        "z0XiwdrCQ9yVIr4O0pxzaAYRxdW", "abf8tHznhSvl9BAElD2cQeRr7do", "zjg4jpK1Wp2kiRvtt5ND0kznako",
        "khZqmwHQicTYoS7Flreb9EddFZC", "hlLXt2tOPT6RRnjiUmoxyG1LTFi", "hTP1DtLGFamjfu8WqjnuQdP1n4i",
        "25ih0Xq2zWbxhhKxwhvswKYQyEr", "u68AjlvlutfEIcpmbYpKcdi09ut", "ztkUQFLlC19CCMYHW9o1zWhJRNq",
    ]

    private static let genres = [
        Genre(id: 18, name: "Drama"), Genre(id: 878, name: "Science Fiction"), Genre(id: 35, name: "Comedy"),
        Genre(id: 10759, name: "Action & Adventure"), Genre(id: 53, name: "Thriller"), Genre(id: 16, name: "Animation"),
    ]

    static var titles: [SlateTitle] {
        let wanted = defaults.object(forKey: "slateCount") != nil ? defaults.integer(forKey: "slateCount") : 21
        return (0..<max(0, min(wanted, 400))).map { index in
            let status: LibraryStatus = [.want, .watching, .watched][index % 3]
            return SlateTitle(
                id: "preview-\(index)",
                tmdbId: 1000 + index,
                mediaType: index % 2 == 0 ? .movie : .tv,
                title: "Preview title \(index + 1)",
                originalTitle: nil,
                overview: "A made-up title for checking layouts.",
                posterPath: "/\(posters[index % posters.count]).jpg",
                backdropPath: nil,
                releaseDate: "\(1996 + index * 3 % 30)-05-01",
                runtime: 96 + index,
                genres: [genres[index % 2], genres[(index / 2) % genres.count]],
                status: status,
                rating: status == .watched ? Double(index % 3 + 1) : nil,
                review: nil,
                favorite: false,
                addedAt: "2026-10-\(String(format: "%02d", index + 1))T00:00:00Z",
                watchedAt: nil,
                updatedAt: "2026-10-01T00:00:00Z",
                position: index,
                tmdbRating: 6 + Double(index % 4),
                tmdbVoteCount: 100,
                imdbId: nil,
                imdbRating: 6.1 + Double(index % 5) * 0.6,
                imdbVotes: nil,
                rottenTomatoesScore: nil,
                metacriticScore: nil,
                currentSeason: nil,
                currentEpisode: nil,
                seasons: nil
            )
        }
    }

    /// The profile's numbers for the preview library, counted roughly the way
    /// the server does (`lib/profile-taste-core.ts`).
    static func taste(_ titles: [SlateTitle]) -> ProfileTaste {
        let empty = defaults.string(forKey: "slateTaste") == "empty"
        let library = empty ? [] : titles
        let watched = library.filter { $0.status == .watched }
        let minutes = watched.reduce(0) { $0 + ($1.mediaType == .movie ? ($1.runtime ?? 0) : 8 * 45) }
        var tally: [String: Int] = [:]
        for title in watched {
            for genre in title.genres ?? [] {
                let name = genre.name == "Science Fiction" ? "Sci-fi" : genre.name == "Action & Adventure" ? "Action" : genre.name
                tally[name, default: 0] += 1
            }
        }
        let tags = max(1, tally.values.reduce(0, +))
        let genres = tally.sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }
            .prefix(5)
            .map { ProfileTaste.GenreShare(name: $0.key, share: Double($0.value) / Double(tags)) }
        let loved = watched.filter { $0.rating == 3 }.count
        let liked = watched.filter { $0.rating == 2 }.count
        let disliked = watched.filter { $0.rating == 1 }.count
        let rated = loved + liked + disliked
        var top = watched.prefix(4).map(ProfileTaste.Poster.init)
        if !top.isEmpty {
            top[0] = ProfileTaste.Poster(
                id: top[0].id, tmdbId: top[0].tmdbId, mediaType: top[0].mediaType, title: top[0].title,
                posterPath: top[0].posterPath, backdropPath: "/i5E9H7Ik0u61ylDDTbmUpTL3Yw.jpg",
                year: top[0].year, status: top[0].status, rating: top[0].rating
            )
        }
        let watching = library.filter { $0.status == .watching }.prefix(2).map { title -> ProfileTaste.Poster in
            var poster = ProfileTaste.Poster(title)
            if title.mediaType == .tv {
                poster.progressLabel = "Season 2, episode 4 of 10"
                poster.progress = 0.4
            }
            return poster
        }
        return ProfileTaste(
            top: top,
            // `-slateTopSuggested 1` shows the Top 4 as pre-picked.
            topSuggested: defaults.bool(forKey: "slateTopSuggested"),
            hours: minutes / 60,
            hoursThisYear: minutes / 150,
            counts: .init(
                watched: watched.count,
                watching: library.filter { $0.status == .watching }.count,
                upNext: library.filter { $0.status == .want }.count,
                lists: empty ? 0 : lists.count
            ),
            total: library.filter { $0.status != .dropped }.count,
            watching: Array(watching),
            recent: watched.suffix(4).reversed().map(ProfileTaste.Poster.init),
            films: watched.filter { $0.mediaType == .movie }.count,
            shows: watched.filter { $0.mediaType == .tv }.count,
            genres: Array(genres),
            ratings: rated >= 5
                ? .init(loved: Double(loved) / Double(rated), liked: Double(liked) / Double(rated), disliked: Double(disliked) / Double(rated), rated: rated, verdict: "Balanced")
                : nil,
            year: .init(year: 2026, months: empty ? Array(repeating: 0, count: 12) : [3, 2, 5, 4, 2, 3, 6, 4, 3, 2, 4, 0], total: empty ? 0 : 38),
            tagline: genres.count >= 2 && watched.count >= 5 ? "Mostly \(genres[0].name.lowercased()) and \(genres[1].name.lowercased())" : nil
        )
    }

    /// A catalogue title as adding it would save it.
    static func added(tmdbId: Int, mediaType: MediaType, status: LibraryStatus) -> SlateTitle {
        SlateTitle(
            id: "added-\(mediaType.rawValue)-\(tmdbId)", tmdbId: tmdbId, mediaType: mediaType,
            title: "Added title", originalTitle: nil, overview: "A made-up title for checking layouts.", posterPath: "/\(posters[0]).jpg",
            backdropPath: nil, releaseDate: "2026-01-01", runtime: 110, genres: [genres[0]], status: status,
            rating: nil, review: nil, favorite: false, addedAt: "2026-11-24T00:00:00Z", watchedAt: nil,
            updatedAt: "2026-11-24T00:00:00Z", position: 0, tmdbRating: 7, tmdbVoteCount: 100, imdbId: nil,
            imdbRating: nil, imdbVotes: nil, rottenTomatoesScore: nil, metacriticScore: nil,
            currentSeason: nil, currentEpisode: nil, seasons: nil
        )
    }

    static var newEpisodes: [NewEpisode] {
        let today = Date()
        let format = DateFormatter()
        format.dateFormat = "yyyy-MM-dd"
        return titles.filter { $0.status == .watching }.prefix(3).enumerated().map { index, title in
            NewEpisode(
                titleId: title.id,
                title: title.title,
                posterPath: title.posterPath,
                season: 5 - index,
                episode: 3 + index,
                episodeName: "Preview",
                airDate: format.string(from: today.addingTimeInterval(-Double(index * 3) * 86_400))
            )
        }
    }

    static var rails: [DiscoverRail] {
        [("recommended", "Based on your library"), ("trending", "Trending this week"),
         ("nowPlaying", "Now playing"), ("service-netflix", "On Netflix")]
            .enumerated().map { rail, entry in
                let (id, name) = entry
                return DiscoverRail(
                    id: id,
                    title: name,
                    items: (0..<10).map { index in
                        DiscoverRailItem(
                            tmdbId: rail * 100 + index,
                            mediaType: .movie,
                            title: "Rail title \(index + 1)",
                            posterPath: "/\(posters[(rail * 5 + index) % posters.count]).jpg",
                            releaseDate: nil,
                            saved: index == 1
                        )
                    }
                )
            }
    }

    static var curatedList: CuratedList {
        CuratedList(
            slug: "preview",
            name: "7 for 007",
            description: "Seven films to watch before the next Bond is cast, in the order we would watch them.",
            curator: "Slate",
            heroPath: "/\(posters[0]).jpg",
            titles: (rails[0].items.prefix(7)).enumerated().map { index, item in
                var item = item
                item.line = "\(2005 + index * 3), as someone memorable"
                return item
            }
        )
    }

    static func search(_ query: String) -> CatalogSearchPayload {
        CatalogSearchPayload(
            results: (0..<8).map { index in
                CatalogTitle(
                    tmdbId: 900 + index,
                    mediaType: index % 3 == 1 ? .tv : .movie,
                    title: index == 0 ? query.capitalized : "\(query.capitalized): Part \(index + 1)",
                    originalTitle: nil,
                    overview: nil,
                    posterPath: "/\(posters[(index + 3) % posters.count]).jpg",
                    backdropPath: nil,
                    releaseDate: "\(2026 - index * 3)-03-01",
                    tmdbRating: 6.4 + Double(index % 4) * 0.4,
                    saved: index == 2 ? SavedTitleReference(id: "preview-2", status: .watched) : nil
                )
            },
            people: [CatalogPerson(id: 77, name: "\(query.capitalized) Ray", profilePath: nil, knownForDepartment: "Acting", knownFor: [])],
            approximate: false,
            approximateQuery: nil
        )
    }

    static var onboarding: OnboardingPayload {
        OnboardingPayload(
            needed: true,
            more: false,
            titles: (0..<10).map { index in
                OnboardingTitle(
                    tmdbId: 3000 + index,
                    mediaType: index % 3 == 0 ? .tv : .movie,
                    title: "Pick \(index + 1): a title worth keeping",
                    overview: "A made-up title for checking the first-run picks. Keep it for later, or pass.",
                    posterPath: "/\(posters[index % posters.count]).jpg",
                    backdropPath: "/\(posters[index % posters.count]).jpg",
                    releaseDate: "\(2026 - index)-04-01",
                    genres: ["Drama", "Thriller"]
                )
            }
        )
    }

    static var lists: [SlateListSummary] {
        guard defaults.bool(forKey: "slateLists") else { return [] }
        return [
            SlateListSummary(
                id: "list-1", slug: "cozy-winter", name: "Cozy winter", description: "For the long dark evenings.",
                createdAt: "2026-11-01T00:00:00Z", updatedAt: "2026-11-01T00:00:00Z", count: 12,
                posterPaths: posters.prefix(4).map { "/\($0).jpg" }, isOwner: true, owner: nil,
                members: [ListPerson(id: "p2", displayName: "Sam", avatarUrl: nil)]
            ),
            SlateListSummary(
                id: "list-2", slug: "a24-horror", name: "A24 horror", description: nil,
                createdAt: "2026-11-01T00:00:00Z", updatedAt: "2026-11-01T00:00:00Z", count: 7,
                posterPaths: posters.dropFirst(5).prefix(3).map { "/\($0).jpg" }, isOwner: false,
                owner: ListPerson(id: "p3", displayName: "Ana", avatarUrl: nil), members: []
            ),
        ]
    }

    static var linkResolution: SharedLinkResolution {
        SharedLinkResolution(
            source: SharedLinkSource(url: "https://example.com", hostname: "example.com", title: "The best films of the year"),
            candidates: (0..<7).map { index in
                SharedLinkCandidate(
                    tmdbId: 500 + index,
                    mediaType: .movie,
                    title: "Found title \(index + 1)",
                    year: "2025",
                    posterPath: "/\(posters[index + 6]).jpg",
                    overview: nil,
                    voteAverage: nil,
                    sourceTitle: "example.com",
                    inLibrary: index == 2
                )
            },
            warning: nil
        )
    }
}

/// Counts dropped frames while a scripted interaction runs: a display link
/// notes every frame that arrives later than one refresh after the last, and
/// how much later. A frame the main thread holds up is a frame the person sees
/// stick. Prints one line per run: `PERF <label> frames=… hitches=…
/// hitchMsPerS=… worstMs=…` (hitch time per second, Apple's hitch ratio).
@MainActor
final class HitchMonitor: NSObject {
    static let shared = HitchMonitor()
    private var link: CADisplayLink?
    private var label = ""
    private var last: CFTimeInterval = 0
    private var started: CFTimeInterval = 0
    private var frames = 0
    private var hitches = 0
    private var hitchTime: Double = 0
    private var worst: Double = 0

    func begin(_ label: String) {
        end()
        self.label = label
        frames = 0; hitches = 0; hitchTime = 0; worst = 0; last = 0
        started = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func end() {
        guard let link else { return }
        link.invalidate()
        self.link = nil
        let seconds = max(CACurrentMediaTime() - started, 0.001)
        print(String(format: "PERF %@ frames=%d hitches=%d hitchMsPerS=%.1f worstMs=%.1f",
                     label, frames, hitches, hitchTime * 1000 / seconds, worst * 1000))
    }

    @objc private func tick(_ link: CADisplayLink) {
        defer { last = link.timestamp }
        guard last > 0 else { return }
        frames += 1
        let expected = 1.0 / 60.0
        let gap = link.timestamp - last
        if gap > expected * 1.5 {
            hitches += 1
            hitchTime += gap - expected
            worst = max(worst, gap)
        }
    }
}

extension Notification.Name {
    /// Debug only: ask the Library to scroll to its end and back.
    static let slatePerfScroll = Notification.Name("slatePerfScroll")
    /// Debug only: ask Space to pan as a finger would.
    static let slatePerfPan = Notification.Name("slatePerfPan")
    /// Debug only: open the card of the poster at the middle of Space.
    static let slatePerfOpen = Notification.Name("slatePerfOpen")
}
#endif
