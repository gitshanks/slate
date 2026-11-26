import Foundation

@MainActor
final class AppModel: ObservableObject {
    enum State: Equatable {
        case launching
        case signedOut
        case signingIn
        case signedIn
    }

    private struct PersistedSession: Codable {
        var tokens: TokenPayload
        var profile: SlateProfile
    }

    @Published private(set) var state: State = .launching
    @Published private(set) var profile: SlateProfile?
    @Published private(set) var titles: [SlateTitle] = []
    @Published private(set) var lists: [SlateList] = []
    @Published private(set) var posterColumns = LandingBackdrop.fallback.posterColumns
    @Published private(set) var avatarData: Data?
    /// The profile's numbers, from the server; nil until first read.
    @Published private(set) var taste: ProfileTaste?
    @Published private(set) var tasteFailed = false
    @Published var presentedError: String?
    @Published var inboundSharedText: String?
    @Published private(set) var newEpisodes: [NewEpisode] = []
    /// Discover's rails. Nil until first asked for; kept for the session, so
    /// coming back to the tab is instant.
    @Published private(set) var discoverRails: [DiscoverRail]?
    /// A link to a list made by Slate (s1ate.space/l/<slug>) opened the app.
    @Published var pendingListSlug: String?

    private let api = APIClient()
    private let keychain = KeychainStore()
    private let localStore = try? LocalLibraryStore()
    private var tokens: TokenPayload?
    private var didBootstrap = false
    private var loadingDiscover = false

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        Task { await refreshLandingBackdrop() }
        #if DEBUG
        if SlatePreview.isOn {
            profile = SlatePreview.profile
            titles = SlatePreview.titles
            newEpisodes = SlatePreview.newEpisodes
            discoverRails = SlatePreview.rails
            state = .signedIn
            return
        }
        #endif
        titles = (try? localStore?.titles()) ?? []

        guard
            let data = try? keychain.load(),
            let persisted = try? JSONDecoder().decode(PersistedSession.self, from: data)
        else {
            state = .signedOut
            return
        }

        tokens = persisted.tokens
        profile = persisted.profile
        state = .signedIn
        Task { await refreshAvatar() }

        // A failed network request must never turn an installed app launch into
        // a surprise sign-in screen. Cached data remains available offline.
        do {
            try await refreshSessionAndLibrary()
        } catch APIClientError.server(let status, _) where status == 401 {
            clearLocalSession()
        } catch {
            presentedError = "You're offline. Showing your saved library."
        }
    }

    private func refreshLandingBackdrop() async {
        guard let backdrop = try? await api.landing(), !backdrop.posterColumns.isEmpty else {
            return
        }
        posterColumns = backdrop.posterColumns
    }

    func finishGoogleSignIn(idToken: String) async {
        await completeSignIn {
            try await api.signInWithGoogle(idToken: idToken, nonce: nil)
        }
    }

    func finishAppleSignIn(idToken: String, rawNonce: String, fullName: String?) async {
        await completeSignIn {
            try await api.signInWithApple(
                idToken: idToken,
                rawNonce: rawNonce,
                fullName: fullName
            )
        }
    }

    func refreshLibrary() async {
        guard let tokens else { return }
        do {
            let snapshot = try await api.library(accessToken: tokens.accessToken)
            apply(snapshot)
        } catch APIClientError.server(let status, _) where status == 401 {
            do {
                try await refreshSessionAndLibrary()
            } catch APIClientError.server(let refreshStatus, _) where refreshStatus == 401 {
                clearLocalSession()
            } catch {
                presentedError = error.localizedDescription
            }
        } catch {
            presentedError = error.localizedDescription
        }
    }

    func titleDetail(id: String) async throws -> TitleDetailPayload {
        try await authenticated { try await api.titleDetail(id: id, accessToken: $0) }
    }

    func search(_ query: String) async throws -> CatalogSearchPayload {
        #if DEBUG
        if SlatePreview.isOn { return SlatePreview.search(query) }
        #endif
        return try await authenticated { try await api.search(query: query, accessToken: $0) }
    }

    /// The next batch of trailers for Previews, leaving out what was shown.
    func previews(seed: String, batch: Int, exclude: [String]) async throws -> PreviewBatch {
        try await api.previews(seed: seed, batch: batch, exclude: exclude)
    }

    /// Asks Slate's AI; the answer arrives as events, line by line.
    func askSlate(_ messages: [AIChatMessage]) -> AsyncThrowingStream<AIChatEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    #if DEBUG
                    if SlatePreview.isOn {
                        for word in "Here are a few that fit, all a little cosy and a little sinister.".split(separator: " ") {
                            try await Task.sleep(for: .milliseconds(60))
                            continuation.yield(.text("\(word) "))
                        }
                        continuation.yield(.done)
                        continuation.finish()
                        return
                    }
                    #endif
                    let bytes = try await authenticated { token in
                        try await api.aiChat(messages: messages, accessToken: token)
                    }
                    for try await line in bytes.lines {
                        if let event = AIChatEvent(line: line) { continuation.yield(event) }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func discover(mediaType: MediaType, tmdbId: Int) async throws -> DiscoverDetailPayload {
        try await authenticated {
            try await api.discoverDetail(mediaType: mediaType, tmdbId: tmdbId, accessToken: $0)
        }
    }

    func person(id: Int) async throws -> PersonDetailPayload {
        try await authenticated { try await api.person(id: id, accessToken: $0) }
    }

    func addCatalogTitle(
        tmdbId: Int,
        mediaType: MediaType,
        status: LibraryStatus = .want
    ) async throws -> SlateTitle {
        #if DEBUG
        if SlatePreview.isOn {
            try await Task.sleep(for: .milliseconds(1500))
            let added = SlatePreview.added(tmdbId: tmdbId, mediaType: mediaType, status: status)
            titles.append(added)
            return added
        }
        #endif
        let title: SlateTitle = try await authenticated {
            try await api.addCatalogTitle(
                tmdbId: tmdbId,
                mediaType: mediaType,
                status: status,
                accessToken: $0
            )
        }
        if let index = titles.firstIndex(where: { $0.id == title.id }) {
            titles[index] = title
        } else {
            titles.append(title)
        }
        try? localStore?.replace(with: titles)
        return title
    }

    func setStatus(titleId: String, status: LibraryStatus) async throws -> SlateTitle {
        #if DEBUG
        if SlatePreview.isOn, let index = titles.firstIndex(where: { $0.id == titleId }) {
            titles[index].status = status
            return titles[index]
        }
        #endif
        return try await mutateTitle { accessToken in
            try await api.updateTitleStatus(id: titleId, status: status, accessToken: accessToken)
        }
    }

    func setRating(titleId: String, rating: Int?) async throws -> SlateTitle {
        try await mutateTitle { accessToken in
            try await api.updateTitleRating(id: titleId, rating: rating, accessToken: accessToken)
        }
    }

    func setReview(titleId: String, review: String) async throws -> SlateTitle {
        try await mutateTitle { accessToken in
            try await api.updateTitleReview(id: titleId, review: review, accessToken: accessToken)
        }
    }

    func removeTitle(id: String) async throws {
        try await authenticated { try await api.removeTitle(id: id, accessToken: $0) }
        titles.removeAll { $0.id == id }
        try? localStore?.replace(with: titles)
    }

    func addTitle(
        _ titleId: String,
        toList listId: String? = nil,
        newListName: String? = nil
    ) async throws -> TitleListOption {
        let list: TitleListOption = try await authenticated {
            try await api.addTitle(
                id: titleId,
                toList: listId,
                newListName: newListName,
                accessToken: $0
            )
        }
        if !lists.contains(where: { $0.id == list.id }) {
            lists.append(
                SlateList(
                    id: list.id,
                    slug: list.slug,
                    name: list.name,
                    description: list.description,
                    createdAt: list.createdAt,
                    updatedAt: list.updatedAt
                )
            )
        }
        return list
    }

    func reorder(status: LibraryStatus, titles ordered: [SlateTitle]) async throws {
        let ids = ordered.map(\.id)
        let original = titles
        let positions = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        titles = titles.map { title in
            guard title.status == status, let position = positions[title.id] else { return title }
            var updated = title
            updated.position = position
            return updated
        }
        do {
            try await authenticated { try await api.reorderStatus(status, titleIds: ids, accessToken: $0) }
            try? localStore?.replace(with: titles)
        } catch {
            titles = original
            throw error
        }
    }

    func listSummaries() async throws -> [SlateListSummary] {
        #if DEBUG
        if SlatePreview.isOn { return SlatePreview.lists }
        #endif
        return try await authenticated { try await api.listSummaries(accessToken: $0).lists }
    }

    func listDetail(id: String) async throws -> SlateListDetailPayload {
        try await authenticated { try await api.listDetail(id: id, accessToken: $0) }
    }

    func createList(name: String, description: String) async throws -> SlateListSummary {
        let summary: SlateListSummary = try await authenticated {
            try await api.createList(name: name, description: description, accessToken: $0)
        }
        lists.append(SlateList(
            id: summary.id,
            slug: summary.slug,
            name: summary.name,
            description: summary.description,
            createdAt: summary.createdAt,
            updatedAt: summary.updatedAt
        ))
        return summary
    }

    func updateList(id: String, name: String, description: String) async throws -> SlateList {
        let list: SlateList = try await authenticated {
            try await api.updateList(id: id, name: name, description: description, accessToken: $0)
        }
        if let index = lists.firstIndex(where: { $0.id == id }) { lists[index] = list }
        return list
    }

    func deleteList(id: String) async throws {
        try await authenticated { try await api.deleteList(id: id, accessToken: $0) }
        lists.removeAll { $0.id == id }
    }

    func addTitleToList(listId: String, titleId: String) async throws {
        try await authenticated {
            try await api.addTitleToList(listId: listId, titleId: titleId, accessToken: $0)
        }
    }

    func removeTitleFromList(listId: String, titleId: String) async throws {
        try await authenticated {
            try await api.removeTitleFromList(listId: listId, titleId: titleId, accessToken: $0)
        }
    }

    func reorder(listId: String, titles: [SlateTitle]) async throws {
        try await authenticated {
            try await api.reorderList(listId, titleIds: titles.map(\.id), accessToken: $0)
        }
    }

    func updateProfile(displayName: String, username: String, isPublic: Bool) async throws {
        let profile: SlateProfile = try await authenticated {
            try await api.updateProfile(
                displayName: displayName,
                username: username,
                isPublic: isPublic,
                accessToken: $0
            )
        }
        self.profile = profile
        try persist()
    }

    func loadTaste() async {
        #if DEBUG
        if SlatePreview.isOn {
            taste = SlatePreview.taste(titles)
            return
        }
        #endif
        do {
            taste = try await authenticated { try await api.profileTaste(accessToken: $0) }
            tasteFailed = false
        } catch {
            tasteFailed = taste == nil
        }
    }

    /// Save the Top 4 in order; the profile shows it at once and the
    /// server's copy replaces it when it answers.
    func setTopTitles(_ ids: [String]) async throws {
        let previous = taste
        taste?.top = ids.compactMap { id in titles.first { $0.id == id }.map(ProfileTaste.Poster.init) }
        taste?.topSuggested = false
        #if DEBUG
        if SlatePreview.isOn { return }
        #endif
        do {
            _ = try await authenticated { try await api.setTopTitles(ids, accessToken: $0) }
        } catch {
            taste = previous
            throw error
        }
        await loadTaste()
    }

    func uploadAvatar(data: Data, mime: String) async throws {
        let url: URL? = try await authenticated {
            try await api.uploadAvatar(data: data, mime: mime, accessToken: $0)
        }
        profile?.avatarUrl = url
        avatarData = data
        profile?.updatedAt = Date().ISO8601Format()
        try persist()
    }

    private func refreshAvatar() async {
        guard let tokens else { return }
        avatarData = try? await api.avatar(accessToken: tokens.accessToken)
    }

    func resolveSharedText(_ text: String) async throws -> SharedLinkResolution {
        #if DEBUG
        if SlatePreview.isOn { return SlatePreview.linkResolution }
        #endif
        return try await authenticated { try await api.resolveSharedText(text, accessToken: $0) }
    }

    func handleOpenURL(_ url: URL) {
        if url.scheme == "slate", url.host == "share" {
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            inboundSharedText = components?.queryItems?.first(where: { $0.name == "text" })?.value
            return
        }
        // slate://l/<slug>, or s1ate.space/l/<slug> once universal links are set up.
        let segments = url.pathComponents.filter { $0 != "/" }
        let slug: String?
        if url.scheme == "slate", url.host == "l" {
            slug = segments.first
        } else if url.scheme == "https", url.host?.hasSuffix("s1ate.space") == true,
                  segments.count >= 2, segments[0] == "l" {
            slug = segments[1]
        } else {
            slug = nil
        }
        guard let clean = slug?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              clean.range(of: #"^[a-z0-9][a-z0-9-]{0,79}$"#, options: .regularExpression) != nil
        else { return }
        pendingListSlug = clean
    }

    func loadDiscover(force: Bool = false) async {
        #if DEBUG
        if SlatePreview.isOn { return }
        #endif
        guard !loadingDiscover, force || discoverRails == nil else { return }
        loadingDiscover = true
        defer { loadingDiscover = false }
        do {
            let payload: DiscoverHomePayload = try await authenticated { try await api.discoverHome(accessToken: $0) }
            discoverRails = payload.rails.filter { !$0.items.isEmpty }
        } catch {
            if discoverRails == nil { discoverRails = [] }
        }
    }

    func curatedList(slug: String) async throws -> CuratedList {
        #if DEBUG
        if SlatePreview.isOn { return SlatePreview.curatedList }
        #endif
        return try await authenticated { try await api.curatedList(slug: slug, accessToken: $0) }
    }

    func addCuratedList(slug: String) async throws -> Int {
        let result: CuratedListAdded = try await authenticated {
            try await api.addCuratedList(slug: slug, accessToken: $0)
        }
        await refreshLibrary()
        return result.added
    }

    /// A first list made from titles already saved (the Library's list prompt).
    func createListFromTitles(name: String, titleIds: [String]) async throws {
        let summary = try await createList(name: name, description: "")
        for titleId in titleIds {
            try? await addTitleToList(listId: summary.id, titleId: titleId)
        }
    }

    /// The first-run picks, when this account still needs them (or `more`
    /// for a second round on a small library). An older server without the
    /// route means no picks.
    func onboarding(more: Bool = false) async -> OnboardingPayload? {
        #if DEBUG
        if SlatePreview.isOn { return more || SlatePreview.sheet == "onboarding" ? SlatePreview.onboarding : nil }
        #endif
        return try? await authenticated { try await api.onboarding(more: more, accessToken: $0) }
    }

    func onboardingSuggestions(kept: [OnboardingPick], passed: [OnboardingPick]) async throws -> [OnboardingTitle] {
        #if DEBUG
        if SlatePreview.isOn { return Array(SlatePreview.onboarding.titles.reversed()) }
        #endif
        return try await authenticated {
            try await api.onboardingSuggestions(kept: kept, passed: passed, accessToken: $0).titles
        }
    }

    func completeOnboarding(_ selections: [OnboardingPick], more: Bool) async throws {
        #if DEBUG
        if SlatePreview.isOn { return }
        #endif
        _ = try await authenticated {
            try await api.completeOnboarding(selections: selections, more: more, accessToken: $0)
        }
        await refreshLibrary()
    }

    func parseImport(_ csv: Data) async throws -> [ImportRow] {
        try await authenticated { try await api.parseImport(csv: csv, accessToken: $0).rows }
    }

    func importBatch(_ rows: [ImportRow]) async throws -> ImportBatchResult {
        try await authenticated { try await api.importBatch(rows, accessToken: $0) }
    }

    func createListInvite(listId: String) async throws -> URL {
        try await authenticated { try await api.createListInvite(listId: listId, accessToken: $0).url }
    }

    func leaveList(listId: String) async throws {
        try await authenticated { try await api.leaveList(listId: listId, accessToken: $0) }
        lists.removeAll { $0.id == listId }
    }

    func removeListMember(listId: String, profileId: String) async throws {
        try await authenticated { try await api.removeListMember(listId: listId, profileId: profileId, accessToken: $0) }
    }

    /// Deletes the account on the server, then forgets it on this device.
    func deleteAccount() async throws {
        #if DEBUG
        if SlatePreview.isOn { return }
        #endif
        try await authenticated { try await api.deleteAccount(accessToken: $0) }
        await signOut()
    }

    func signOut() async {
        let accessToken = tokens?.accessToken
        clearLocalSession()
        if let accessToken { try? await api.logout(accessToken: accessToken) }
    }

    func hasSaved(_ item: DiscoverRailItem) -> Bool {
        titles.contains { $0.tmdbId == item.tmdbId && $0.mediaType == item.mediaType }
    }

    func titles(in status: LibraryStatus) -> [SlateTitle] {
        titles
            .filter { $0.status == status }
            .sorted {
                if $0.position == $1.position { return $0.addedAt > $1.addedAt }
                return $0.position < $1.position
            }
    }

    private func completeSignIn(
        operation: () async throws -> SessionPayload
    ) async {
        state = .signingIn
        presentedError = nil
        do {
            let session = try await operation()
            tokens = session.tokens
            profile = session.user
            try persist()
            state = .signedIn
            Task { await refreshAvatar() }
            await refreshLibrary()
        } catch {
            state = .signedOut
            presentedError = error.localizedDescription
        }
    }

    private func refreshSessionAndLibrary() async throws {
        try await refreshSessionOnly()
        guard let refreshed = tokens else { return }
        let snapshot = try await api.library(accessToken: refreshed.accessToken)
        apply(snapshot)
    }

    private func refreshSessionOnly() async throws {
        guard let current = tokens else { return }
        let refreshed = try await api.refresh(refreshToken: current.refreshToken)
        tokens = refreshed
        try persist()
    }

    private func mutateTitle(
        operation: (String) async throws -> SlateTitle
    ) async throws -> SlateTitle {
        let updated: SlateTitle = try await authenticated(operation)
        if let index = titles.firstIndex(where: { $0.id == updated.id }) {
            titles[index] = updated
        }
        try? localStore?.replace(with: titles)
        return updated
    }

    private func authenticated<Value>(
        _ operation: (String) async throws -> Value
    ) async throws -> Value {
        guard let current = tokens else { throw APIClientError.invalidConfiguration }
        do {
            return try await operation(current.accessToken)
        } catch APIClientError.server(let status, _) where status == 401 {
            try await refreshSessionOnly()
            guard let refreshed = tokens else { throw APIClientError.invalidConfiguration }
            return try await operation(refreshed.accessToken)
        }
    }

    private func apply(_ snapshot: LibrarySnapshot) {
        titles = snapshot.titles
        lists = snapshot.lists
        newEpisodes = snapshot.newEpisodes ?? []
        try? localStore?.replace(with: snapshot.titles)
    }

    private func persist() throws {
        guard let tokens, let profile else { return }
        let value = PersistedSession(tokens: tokens, profile: profile)
        try keychain.save(JSONEncoder().encode(value))
    }

    private func clearLocalSession() {
        tokens = nil
        profile = nil
        taste = nil
        avatarData = nil
        titles = []
        lists = []
        newEpisodes = []
        discoverRails = nil
        pendingListSlug = nil
        try? keychain.clear()
        try? localStore?.clear()
        state = .signedOut
    }
}
