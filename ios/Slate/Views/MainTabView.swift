import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Where a search result or a link leads from the top of any screen.
enum SlateRoute: Hashable {
    case title(SlateTitle)
    case catalog(CatalogTitle)
    case person(Int)
    case results(String)
    case settings
}

struct MainTabView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var search = SearchSession()
    @StateObject private var cards = TitleCardController()
    @State private var selection: SlateTab = .library
    @State private var showProfile = false
    @State private var showImport = false
    @State private var importText: String?
    /// Each screen keeps its own navigation, and the tabs stay alive once
    /// visited, so going back to one is a cut, not a rebuild.
    @State private var paths: [String: NavigationPath] = [:]
    @State private var kept: [String] = [SlateTab.library.rawValue]
    @State private var previewsSearch = false
    // The Library's shelf, filters and view outlive a visit to another tab.
    @State private var shelf: Shelf = .upNext
    @State private var filters = LibraryFilters()
    @State private var viewMode: LibraryViewMode = .shelf
    @State private var onboarding: OnboardingPayload?
    @State private var importingHistory = false

    private struct ListLink: Identifiable {
        let id: String
    }

    private var screenKey: String { showProfile ? "profile" : selection.rawValue }

    private func path(_ key: String) -> Binding<NavigationPath> {
        Binding(get: { paths[key] ?? NavigationPath() }, set: { paths[key] = $0 })
    }

    private func push(_ route: SlateRoute) {
        paths[screenKey, default: NavigationPath()].append(route)
    }

    private func resetPath() {
        paths[screenKey] = NavigationPath()
    }

    var body: some View {
        SlateChrome(
            selection: Binding(
                get: { selection },
                set: { tab in
                    showProfile = false
                    search.dismiss()
                    resetPath()
                    selection = tab
                }
            ),
            profileIsOpen: showProfile,
            // Previews and the profile run edge to edge, with no top bar.
            showsTopBar: !showProfile && selection != .previews,
            showsSearch: !showProfile,
            viewMode: !showProfile && selection == .library ? $viewMode : nil,
            onLogo: {
                showProfile = false
                search.dismiss()
                resetPath()
                selection = .library
            },
            onAdd: {
                if selection == .previews && !showProfile {
                    previewsSearch = true
                } else {
                    resetPath()
                    showProfile = false
                    search.activate()
                }
            },
            onProfile: {
                search.dismiss()
                resetPath()
                showProfile.toggle()
            },
            onOpenTitle: { push(SlateRoute.title($0)) },
            onOpenCatalog: { push(SlateRoute.catalog($0)) },
            onOpenPerson: { push(SlateRoute.person($0)) }
        ) {
            ZStack {
                ForEach(kept, id: \.self) { key in
                    let visible = key == screenKey
                    NavigationStack(path: path(key)) {
                        screen(key)
                            .navigationDestination(for: SlateRoute.self) { route in
                                switch route {
                                case .title(let title): TitleDetailView(title: title)
                                case .catalog(let title): CatalogDestination(title: title)
                                case .person(let id): PersonView(personId: id)
                                case .results(let query): SearchResultsScreen(query: query)
                                case .settings: ProfileSettingsView()
                                }
                            }
                    }
                    .opacity(visible ? 1 : 0)
                    .allowsHitTesting(visible)
                    .accessibilityHidden(!visible)
                    .zIndex(visible ? 1 : 0)
                    // A screen kept out of sight must not hide the chrome.
                    .transformPreference(SlateChromeHidden.self) { if !visible { $0 = false } }
                }
            }
            .slateArrive(on: screenKey)
            .onChange(of: screenKey, initial: true) { _, key in
                if !kept.contains(key) { kept.append(key) }
                // Previews plays video and Profile is cheap to make again:
                // neither is kept once left.
                kept.removeAll { ($0 == SlateTab.previews.rawValue || $0 == "profile") && $0 != key }
            }
        }
        .overlay { TitleCardLayer() }
        .environmentObject(search)
        .environmentObject(cards)
        .onAppear { cards.onNavigate = { push($0) } }
        // A card belongs to the screen it opened over.
        .onChange(of: screenKey) { _, _ in cards.dismiss(animated: false) }
        .onChange(of: search.isActive) { _, active in if active { cards.dismiss(animated: false) } }
        .onChange(of: search.resultsQuery) { _, value in
            guard let value else { return }
            push(SlateRoute.results(value.text))
            search.resultsQuery = nil
        }
        .onChange(of: search.linkText) { _, value in
            guard let value else { return }
            importText = value
            showImport = true
            search.linkText = nil
        }
        .onChange(of: model.inboundSharedText) { _, value in
            guard let value else { return }
            search.dismiss()
            importText = value
            showImport = true
        }
        .sheet(isPresented: $showImport, onDismiss: {
            model.inboundSharedText = nil
            importText = nil
        }) {
            ImportRecommendationsView(
                initialText: importText,
                onClose: { showImport = false }
            )
        }
        .fullScreenCover(item: $onboarding) { payload in
            OnboardingView(payload: payload) {
                onboarding = nil
                shelf = .upNext
                selection = .library
            }
        }
        .sheet(isPresented: $importingHistory) {
            ImportHistoryView(onOpenLibrary: {
                showProfile = false
                selection = .library
            })
        }
        .task {
            // A new account starts with the picks, as on the web.
            if let payload = await model.onboarding(), payload.needed, !payload.titles.isEmpty {
                onboarding = payload
            }
        }
        .sheet(item: $search.askPrompt) { prompt in
            AskSlateView(firstQuestion: prompt.text)
        }
        .sheet(isPresented: $previewsSearch) {
            PreviewsSearchSheet()
                .environmentObject(search)
        }
        .sheet(
            item: Binding(
                get: { model.pendingListSlug.map(ListLink.init(id:)) },
                set: { if $0 == nil { model.pendingListSlug = nil } }
            )
        ) { link in
            CuratedListScreen(
                slug: link.id,
                onClose: { model.pendingListSlug = nil },
                onOpenLists: {
                    model.pendingListSlug = nil
                    showProfile = false
                    selection = .lists
                }
            )
        }
        .tint(SlatePalette.accent)
        #if DEBUG
        .onAppear {
            switch SlatePreview.tab {
            case "discover": selection = .discover
            case "previews": selection = .previews
            case "lists": selection = .lists
            case "profile": showProfile = true
            default: break
            }
            switch SlatePreview.shelf {
            case "all": shelf = .all
            case "watching": shelf = .watching
            case "watched": shelf = .watched
            default: break
            }
            if SlatePreview.view == "space" { viewMode = .space }
            if let format = SlatePreview.format { filters.format = format }
            if SlatePreview.sheet == "import" { model.inboundSharedText = "https://example.com" }
            if SlatePreview.sheet == "list" { model.pendingListSlug = "preview" }
            if SlatePreview.sheet == "history" { importingHistory = true }
            if SlatePreview.sheet == "search" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    search.activate()
                    if let query = SlatePreview.query { search.query = query }
                }
            }
            if SlatePreview.sheet == "results", let query = SlatePreview.query { push(SlateRoute.results(query)) }
            if SlatePreview.sheet == "ask" { search.askPrompt = .init(text: SlatePreview.query ?? "cozy autumn mysteries") }
            if let perf = SlatePreview.perf { Task { await runPerf(perf) } }
            if let index = SlatePreview.moveShelf, Shelf.allCases.indices.contains(index) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { shelf = Shelf.allCases[index] }
            }
        }
        #endif
    }

    #if DEBUG
    /// A scripted interaction for measuring dropped frames (`-slatePerf`).
    private func runPerf(_ scenario: String) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        await wait(4)
        switch scenario {
        case "tabs-warm":
            // Every tab visited once first: what a switch costs after that.
            for tab in [SlateTab.discover, .lists, .library] {
                selection = tab
                await wait(1)
            }
            HitchMonitor.shared.begin("tabs-warm")
            for step in 0..<12 {
                selection = [SlateTab.discover, .lists, .library][step % 3]
                await wait(0.7)
            }
        case "tabs":
            HitchMonitor.shared.begin("tabs")
            for step in 0..<12 {
                selection = [SlateTab.discover, .lists, .library][step % 3]
                await wait(0.7)
            }
        case "scroll":
            HitchMonitor.shared.begin("scroll")
            NotificationCenter.default.post(name: .slatePerfScroll, object: nil)
            await wait(5)
        case "space":
            viewMode = .space
            await wait(3)
            HitchMonitor.shared.begin("space")
            NotificationCenter.default.post(name: .slatePerfPan, object: nil)
            await wait(4)
        default:
            return
        }
        HitchMonitor.shared.end()
    }
    #endif

    /// Another round of picks for a small library ("Pick a few").
    private func pickMore() async {
        if let payload = await model.onboarding(more: true), payload.needed, !payload.titles.isEmpty {
            onboarding = payload
        } else {
            search.activate()
        }
    }

    @ViewBuilder
    private func screen(_ key: String) -> some View {
        if key == "profile" {
            ProfileView(
                onOpenShelf: { value in
                    shelf = value
                    viewMode = .shelf
                    showProfile = false
                    selection = .library
                },
                onOpenSpace: {
                    viewMode = .space
                    showProfile = false
                    selection = .library
                },
                onOpenLists: {
                    showProfile = false
                    selection = .lists
                },
                onSettings: { push(.settings) },
                onFind: {
                    showProfile = false
                    selection = .library
                    search.activate()
                },
                onImport: { importingHistory = true }
            )
        } else {
            rootScreen(SlateTab(rawValue: key) ?? .library)
        }
    }

    @ViewBuilder
    private func rootScreen(_ tab: SlateTab) -> some View {
        switch tab {
        case .library:
            LibraryScreen(
                shelf: $shelf,
                filters: $filters,
                viewMode: viewMode,
                query: search.trimmed,
                onAdd: { search.activate() },
                onAddFromLink: {
                    importText = nil
                    showImport = true
                },
                onOpenTitle: { push(SlateRoute.title($0)) },
                onPickMore: { Task { await pickMore() } },
                onImport: { importingHistory = true }
            )
        case .discover:
            DiscoverHomeScreen()
        case .previews:
            PreviewsScreen()
        case .lists:
            ListsScreen()
        }
    }
}

/// The add button on Previews, where there is no search field to focus: the
/// same search, in a sheet.
private struct PreviewsSearchSheet: View {
    @EnvironmentObject private var search: SearchSession
    @Environment(\.dismiss) private var dismiss
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 10) {
                SmartSearchBar()
                SearchPanel(
                    onOpenTitle: { path.append(SlateRoute.title($0)) },
                    onOpenCatalog: { path.append(SlateRoute.catalog($0)) },
                    onOpenPerson: { path.append(SlateRoute.person($0)) }
                )
                Spacer(minLength: 0)
            }
            .padding(SlateMetrics.gutter)
            .background(SlatePalette.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SlateRoute.self) { route in
                switch route {
                case .title(let title): TitleDetailView(title: title)
                case .catalog(let title): CatalogDestination(title: title)
                case .person(let id): PersonView(personId: id)
                case .results(let query): SearchResultsScreen(query: query)
                case .settings: ProfileSettingsView()
                }
            }
        }
        .onAppear { search.activate() }
        .onDisappear { search.dismiss() }
        .onChange(of: search.resultsQuery) { _, value in
            guard let value else { return }
            path.append(SlateRoute.results(value.text))
            search.resultsQuery = nil
        }
        .onChange(of: search.askPrompt?.id) { _, value in if value != nil { dismiss() } }
        .onChange(of: search.linkText) { _, value in if value != nil { dismiss() } }
    }
}

struct PosterDragPreview: View {
    let title: SlateTitle
    var body: some View {
        CachedAsyncImage(url: title.posterURL) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            SlatePalette.placeholder
        }
        .frame(width: 120, height: 180)
        .clipShape(.rect(cornerRadius: 12))
        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
    }
}

struct PosterReorderDelegate: DropDelegate {
    let target: SlateTitle
    @Binding var items: [SlateTitle]
    @Binding var dragging: SlateTitle?
    let onCommit: ([SlateTitle]) -> Void

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging.id != target.id,
              let from = items.firstIndex(where: { $0.id == dragging.id }),
              let to = items.firstIndex(where: { $0.id == target.id }) else { return }
        withAnimation(.smooth(duration: 0.18)) {
            items.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        onCommit(items)
        return true
    }

    func dropExited(info: DropInfo) {}
}

struct ProfileAvatarButton: View {
    let profile: SlateProfile?
    let data: Data?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let data, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    CachedAsyncImage(url: profile?.avatarUrl) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Circle().fill(SlatePalette.text.opacity(0.1)).overlay {
                            Text(initials).font(.caption2.bold()).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .frame(width: 30, height: 30)
            .clipShape(.circle)
            .overlay { Circle().stroke(SlatePalette.text.opacity(0.15), lineWidth: 0.7) }
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(SlatePressStyle())
        .accessibilityLabel("Profile")
    }

    private var initials: String {
        (profile?.displayName ?? "S").split(separator: " ").prefix(2)
            .compactMap(\.first).map(String.init).joined().uppercased()
    }
}
