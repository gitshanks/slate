import SwiftUI
import WebKit

/// Previews (`/previews` on the web): one trailer per screen, swiped up and
/// down. Each says why it is here, then the name, year, type, genre and score,
/// and its actions: Up Next, add to a list, details, pause and sound.
struct PreviewsScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var cards: TitleCardController
    @State private var items: [PreviewItem] = []
    @State private var current: String?
    @State private var batch = 0
    @State private var loadingMore = false
    @State private var failed = false
    @State private var playing = true
    @State private var muted = true
    @State private var seed = UUID().uuidString.replacingOccurrences(of: "-", with: "")

    var body: some View {
        // The feed runs edge to edge, so every slide is exactly one screen and
        // one swipe is exactly one slide, as on TikTok and the web's feed
        // (`snap-y snap-mandatory`, `snap-always`). The safe area is read here
        // and kept inside each slide instead, so it never shifts a page.
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            // A card opens in the space between the status bar and the dock.
            let screen = proxy.frame(in: .global)
            let region = CGRect(
                x: screen.minX, y: screen.minY,
                width: screen.width, height: max(0, screen.height - SlateMetrics.dockHeight - 12)
            )
            ZStack {
                SlatePalette.background
                if items.isEmpty {
                    if failed {
                        SlateEmptyMessage(title: "Previews didn't load", message: "Check your connection, then try again.")
                            .overlay(alignment: .bottom) {
                                SlateSecondaryButton("Try again") { Task { await load() } }
                                    .frame(width: 160)
                                    .offset(y: 70)
                            }
                    } else {
                        ProgressView().tint(SlatePalette.mutedText)
                    }
                } else {
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) {
                            ForEach(items) { item in
                                PreviewSlide(
                                    item: item,
                                    active: current == item.id,
                                    playing: playing,
                                    muted: muted,
                                    insets: insets,
                                    onTogglePlay: { playing.toggle() },
                                    onToggleSound: { muted.toggle() },
                                    onDetails: { anchor in
                                        cards.present(catalog: item.railItem, anchor: anchor, region: region)
                                    }
                                )
                                .containerRelativeFrame([.horizontal, .vertical])
                                .id(item.id)
                                .onAppear { if item.id == items.last?.id { Task { await load() } } }
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $current)
                    .scrollIndicators(.hidden)
                    .scrollDisabled(cards.presentation != nil)
                    .accessibilityIdentifier("previews.feed")
                }
            }
            .ignoresSafeArea()
        }
        .task { if items.isEmpty { await load() } }
    }

    private func load() async {
        guard !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let saved = model.titles.map { "\($0.mediaType.rawValue):\($0.tmdbId)" }
            let shown = items.map(\.key)
            let next = try await model.previews(seed: seed, batch: batch, exclude: shown + saved)
            let fresh = next.items.filter { item in !items.contains { $0.key == item.key } }
            items.append(contentsOf: fresh)
            batch += 1
            if current == nil { current = items.first?.id }
            failed = false
        } catch {
            failed = items.isEmpty
        }
    }
}

/// One trailer and its caption.
private struct PreviewSlide: View {
    @EnvironmentObject private var model: AppModel
    let item: PreviewItem
    let active: Bool
    let playing: Bool
    let muted: Bool
    /// The screen's safe area, which the slide keeps clear itself.
    let insets: EdgeInsets
    let onTogglePlay: () -> Void
    let onToggleSound: () -> Void
    /// Opens the title's card, beside the button on a wide screen.
    let onDetails: (CGRect) -> Void
    @State private var adding = false
    @State private var openingCard = false
    /// The shelf just picked, shown before the server answers.
    @State private var pendingStatus: LibraryStatus?
    @State private var listPicker: SlateTitle?

    private var saved: SlateTitle? {
        model.titles.first { $0.tmdbId == item.tmdbId && $0.mediaType == item.mediaType }
    }

    var body: some View {
        // The web's slide: the trailer centred in all the room above the
        // caption. The caption keeps one height whatever the title, so the
        // trailer sits in the same place on every slide.
        VStack(spacing: 0) {
            ZStack {
                CachedAsyncImage(url: item.backdropURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    SlatePalette.placeholder
                }
                if active {
                    PreviewPlayer(videoKey: item.videoKey, playing: playing, muted: muted)
                        .transition(.opacity)
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).stroke(SlatePalette.text.opacity(0.08), lineWidth: 1) }
            .padding(.horizontal, 8)
            .animation(.easeOut(duration: 0.3), value: active)
            .accessibilityIdentifier("previews.trailer")
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 0) {
                SlateMonoLabel(item.sourceLabel ?? " ", color: SlatePalette.accent, size: 10)
                    .accessibilityHidden(item.sourceLabel == nil)
                Text(item.title)
                    .font(.system(size: 30, weight: .semibold))
                    .tracking(-1)
                    .foregroundStyle(SlatePalette.text)
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.top, 8)
                HStack(spacing: 8) {
                    if let year = item.year { SlateMonoLabel(year, size: 10); SlateMonoLabel("·", size: 10) }
                    SlateMonoLabel(item.mediaType == .movie ? "Film" : "Series", size: 10)
                    if let genre = item.genreName { SlateMonoLabel("·", size: 10); SlateMonoLabel(genre, size: 10) }
                    if let score = item.voteAverage, score > 0 {
                        SlateMonoLabel("·", size: 10)
                        SlateMonoLabel(String(format: "%.1f", score), size: 10)
                    }
                }
                .lineLimit(1)
                .padding(.top, 6)

                HStack(spacing: 8) {
                    saveControl
                    circleButton("text.badge.plus", label: "Add \(item.title) to a list") {
                        Task { await openListPicker() }
                    }
                    circleButton("info.circle", label: "View details for \(item.title)") { openingCard = true }
                        .modifier(FrameReporter(active: openingCard) { frame in
                            openingCard = false
                            onDetails(frame)
                        })
                    Spacer(minLength: 0)
                    circleButton(playing ? "pause.fill" : "play.fill", label: playing ? "Pause previews" : "Play previews", quiet: true, action: onTogglePlay)
                    circleButton(muted ? "speaker.slash" : "speaker.wave.2", label: muted ? "Unmute previews" : "Mute previews", quiet: true, action: onToggleSound)
                }
                .padding(.top, 16)
            }
            .padding(.top, 24)
            .padding(.horizontal, 16)
        }
        .padding(.top, max(8, insets.top))
        .padding(.leading, insets.leading)
        .padding(.trailing, insets.trailing)
        .padding(.bottom, insets.bottom + SlateMetrics.dockHeight + 18)
        .background {
            // The web's ambient glow: the backdrop, blurred far behind the slide.
            CachedAsyncImage(url: item.backdropURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.clear
            }
            .blur(radius: 60)
            .opacity(0.32)
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
        .clipped()
        .sheet(item: $listPicker) { title in
            AddToListSheet(title: title)
        }
    }

    /// The web's `SaveControl`: Up Next until the title is saved, then the
    /// shelf it is on, which opens the shelves to move it.
    @ViewBuilder
    private var saveControl: some View {
        if let saved {
            let status = pendingStatus ?? saved.status
            Menu {
                Picker("Shelf", selection: Binding(get: { status }, set: { move(saved, to: $0) })) {
                    ForEach(LibraryStatus.allCases) { Text($0.label).tag($0) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(status.label).font(.system(size: 15, weight: .semibold))
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).opacity(0.6)
                }
                .foregroundStyle(SlatePalette.accent)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(SlatePalette.accent.opacity(0.1), in: .capsule)
                .overlay { Capsule().stroke(SlatePalette.accent.opacity(0.25), lineWidth: 1) }
            }
            .accessibilityLabel("\(item.title) is in \(status.label). Change shelf")
            .accessibilityIdentifier("previews.shelf")
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        } else {
            Button {
                Task {
                    if await save(.want) != nil {
                        SlateToasts.shared.show("\(item.title) is in your library")
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    if adding {
                        ProgressView().controlSize(.small).tint(SlatePalette.onAccent)
                    } else {
                        Image(systemName: "plus").font(.system(size: 14, weight: .bold))
                    }
                    Text(adding ? "Adding…" : "Up Next").font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(SlatePalette.onAccent)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(SlatePalette.accent, in: .capsule)
                .opacity(adding ? 0.6 : 1)
            }
            .buttonStyle(SlatePressStyle())
            .disabled(adding)
            .accessibilityLabel(adding ? "Adding \(item.title)" : "Save \(item.title) to Up Next")
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }

    private func move(_ title: SlateTitle, to status: LibraryStatus) {
        guard status != (pendingStatus ?? title.status) else { return }
        pendingStatus = status
        Task {
            do { _ = try await model.setStatus(titleId: title.id, status: status) }
            catch { SlateToasts.shared.show(error.localizedDescription, error: true) }
            pendingStatus = nil
        }
    }

    private func circleButton(_ icon: String, label: String, quiet: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(quiet ? SlatePalette.mutedText : SlatePalette.text)
                .frame(width: 44, height: 44)
                .background(SlatePalette.surface.opacity(0.9), in: .circle)
                .overlay { Circle().stroke(SlatePalette.border, lineWidth: 1) }
        }
        .buttonStyle(SlatePressStyle())
        .accessibilityLabel(label)
    }

    @discardableResult
    private func save(_ status: LibraryStatus) async -> SlateTitle? {
        if let saved { return saved }
        adding = true
        do {
            let title = try await model.addCatalogTitle(tmdbId: item.tmdbId, mediaType: item.mediaType, status: status)
            withAnimation(.smooth(duration: 0.25)) { adding = false }
            return title
        } catch {
            adding = false
            SlateToasts.shared.show(error.localizedDescription, error: true)
            return nil
        }
    }

    /// A list holds saved titles, so adding to one saves the title first.
    private func openListPicker() async {
        if let title = await save(.want) { listPicker = title }
    }
}

/// The YouTube player for the trailer on screen, driven through the IFrame API
/// so pause and sound follow the buttons under it.
private struct PreviewPlayer: UIViewRepresentable {
    let videoKey: String
    let playing: Bool
    let muted: Bool

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        let id = videoKey.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        let html = """
        <!doctype html><html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
        <style>html,body,#p{width:100%;height:100%;margin:0;background:transparent;overflow:hidden}</style>
        </head><body><div id="p"></div>
        <script src="https://www.youtube.com/iframe_api"></script>
        <script>
        var player, ready = false, want = { play: \(playing), mute: \(muted) };
        function apply() { if (!ready) return;
          want.mute ? player.mute() : player.unMute();
          want.play ? player.playVideo() : player.pauseVideo(); }
        function onYouTubeIframeAPIReady() {
          player = new YT.Player('p', { videoId: '\(id)', host: 'https://www.youtube-nocookie.com',
            playerVars: { autoplay: 1, mute: 1, playsinline: 1, controls: 0, rel: 0, modestbranding: 1, loop: 1, playlist: '\(id)' },
            events: { onReady: function () { ready = true; apply(); } } });
        }
        function slate(play, mute) { want = { play: play, mute: mute }; apply(); }
        </script></body></html>
        """
        webView.loadHTMLString(html, baseURL: URL(string: "https://www.s1ate.space"))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        webView.evaluateJavaScript("slate(\(playing), \(muted))")
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: ()) {
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
    }
}

/// A catalogue title known only by its TMDB id: your own page once saved.
struct CatalogDestinationByID: View {
    @EnvironmentObject private var model: AppModel
    let mediaType: MediaType
    let tmdbId: Int

    var body: some View {
        if let saved = model.titles.first(where: { $0.tmdbId == tmdbId && $0.mediaType == mediaType }) {
            TitleDetailView(title: saved)
        } else {
            DiscoverTitleView(mediaType: mediaType, tmdbId: tmdbId)
        }
    }
}
