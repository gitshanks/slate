import SwiftUI

/// The title card of the web's shelf and Space (`CollectionTitleDetailOverlay`
/// and `TitleDetailSlab` in components/spatial-poster-grid.tsx): a card that
/// opens over the collection instead of a page pushed over it. On a phone it
/// sits in the middle of the space between the controls and the dock; from
/// 768 pt wide it sits beside the poster it came from. It slides in from 28 pt
/// to the side with a slight turn, stays turned a little, scrolls inside
/// itself, and closes from its ✕ or a tap anywhere outside it.
@MainActor
final class TitleCardController: ObservableObject {
    struct Presentation: Identifiable, Equatable {
        let title: SlateTitle
        /// The poster it came from, in screen coordinates (wide screens).
        var anchor: CGRect?
        /// The space the card is framed in: below the collection's controls,
        /// above the dock, in screen coordinates.
        var region: CGRect
        var id: String { title.id }
    }

    @Published private(set) var presentation: Presentation?
    @Published private(set) var leaving = false
    /// Where the card should send a tapped title, person or recommendation.
    var onNavigate: (SlateRoute) -> Void = { _ in }

    func present(_ title: SlateTitle, anchor: CGRect?, region: CGRect) {
        leaving = false
        presentation = Presentation(title: title, anchor: anchor, region: region)
    }

    /// Plays the card out (150 ms), then removes it.
    func dismiss(animated: Bool = true) {
        guard presentation != nil else { return }
        guard animated else { presentation = nil; return }
        leaving = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, self.leaving else { return }
            self.presentation = nil
            self.leaving = false
        }
    }

    func navigate(_ route: SlateRoute) {
        dismiss(animated: false)
        onNavigate(route)
    }
}

/// Everything above the app while a card is open: a clear layer that closes
/// it on any tap, and the card in its place.
struct TitleCardLayer: View {
    @EnvironmentObject private var cards: TitleCardController

    var body: some View {
        GeometryReader { proxy in
            if let presentation = cards.presentation {
                let screen = proxy.frame(in: .global)
                let frame = placement(for: presentation, in: screen)
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(.rect)
                        .onTapGesture { cards.dismiss() }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("Close title details")
                    TitleCard(
                        title: presentation.title,
                        maxHeight: frame.maxHeight,
                        leaving: cards.leaving,
                        onClose: { cards.dismiss() },
                        onNavigate: { cards.navigate($0) }
                    )
                    .id(presentation.id)
                    .frame(width: frame.width)
                    .position(x: frame.center.x - screen.minX, y: frame.center.y - screen.minY)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(cards.presentation != nil)
    }

    private struct Placement {
        let center: CGPoint
        let width: CGFloat
        let maxHeight: CGFloat
    }

    /// The web's frame: 84% of the width up to 432 pt, at most 69% of the
    /// screen (and 688 pt) tall, inside the region with 12 pt to spare.
    private func placement(for presentation: TitleCardController.Presentation, in screen: CGRect) -> Placement {
        let region = presentation.region
        let inset: CGFloat = 12
        let slabWidth = min(screen.width * 0.84, 432)
        let maxHeight = max(1, min(screen.height * 0.69, 688, region.height - inset * 2))
        let narrow = screen.width < 768
        guard !narrow, let anchor = presentation.anchor else {
            return Placement(center: CGPoint(x: region.midX, y: region.midY), width: min(slabWidth, region.width - inset * 2), maxHeight: maxHeight)
        }
        // Beside the poster, on whichever side has more room.
        let edge: CGFloat = 24, gap: CGFloat = 20
        let roomRight = region.maxX - anchor.maxX - gap - edge
        let roomLeft = anchor.minX - region.minX - gap - edge
        let right = roomRight >= roomLeft
        let width = max(260, min(slabWidth, right ? roomRight : roomLeft))
        let x = right ? anchor.maxX + gap + width / 2 : anchor.minX - gap - width / 2
        let half = maxHeight / 2
        let y = min(region.maxY - inset - half, max(region.minY + inset + half, anchor.midY))
        return Placement(center: CGPoint(x: x, y: y), width: width, maxHeight: maxHeight)
    }
}

/// The card itself (`TitleDetailSlab`).
struct TitleCard: View {
    @EnvironmentObject private var model: AppModel
    let title: SlateTitle
    let maxHeight: CGFloat
    let leaving: Bool
    let onClose: () -> Void
    let onNavigate: (SlateRoute) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var detail: TitleDetailPayload?
    @State private var loading = true
    @State private var sheet: Sheet?
    @State private var confirmRemove = false
    @State private var trailer: TrailerPresentation?

    private enum Sheet: String, Identifiable {
        case lists, note, providers
        var id: String { rawValue }
    }

    /// The title as the app knows it now, so a change made here shows at once.
    private var current: SlateTitle {
        model.titles.first { $0.id == title.id } ?? detail?.title ?? title
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SlateMonoLabel(current.mediaType == .movie ? "Film" : "Series", color: SlatePalette.accent.opacity(0.75), size: 10)
                    .padding(.trailing, 56)
                Text(current.title)
                    .font(.system(size: 26, weight: .semibold))
                    .tracking(-1)
                    .foregroundStyle(SlatePalette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                    .padding(.trailing, 56)
                facts.padding(.top, 16)
                scores
                actions.padding(.top, 20)
                if let overview = current.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.system(size: 13))
                        .lineSpacing(5)
                        .foregroundStyle(SlatePalette.text.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 24)
                }
                if loading {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small).tint(SlatePalette.mutedText)
                        Text("Loading details").font(.system(size: 12)).foregroundStyle(SlatePalette.mutedText)
                    }
                    .padding(.top, 20)
                } else if let detail {
                    Group {
                        people("Cast", detail.cast)
                        people("Crew", detail.crew)
                        if let review = current.review, !review.isEmpty { note(review) }
                        recommendations(detail.recommendations)
                    }
                    .transition(.opacity.combined(with: .offset(y: 6)))
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .background(alignment: .top) { backdrop }
        .background(SlatePalette.surface)
        .clipShape(.rect(cornerRadius: 26))
        .overlay { RoundedRectangle(cornerRadius: 26).stroke(SlatePalette.border, lineWidth: 1) }
        .overlay(alignment: .topTrailing) { closeButton }
        .shadow(color: .black.opacity(0.45), radius: 40, y: 24)
        // Slides in from 28 pt to the side with a turn of 5°, and stays
        // turned 1.5°, as the web's card does.
        .rotation3DEffect(.degrees(shown ? -1.5 : -5), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .offset(x: shown || reduceMotion ? 0 : 28)
        .scaleEffect(leaving ? 0.975 : 1)
        .opacity(leaving ? 0 : shown || reduceMotion ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: leaving)
        .onAppear {
            withAnimation(reduceMotion ? nil : .interpolatingSpring(mass: 0.8, stiffness: 260, damping: 28)) { shown = true }
        }
        .task(id: title.id) { await load() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(current.title) details")
        .accessibilityAddTraits(.isModal)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .lists:
                AddToListSheet(title: current)
            case .note:
                NoteEditorSheet(title: current.title, initialValue: current.review ?? "") { review in
                    do { _ = try await model.setReview(titleId: current.id, review: review); return true }
                    catch { model.presentedError = error.localizedDescription; return false }
                }
                .presentationDetents([.medium, .large])
            case .providers:
                ProviderPickerSheet(titleName: current.title, providers: detail?.watchProviders)
                    .presentationDetents([.medium, .large])
            }
        }
        .fullScreenCover(item: $trailer) { TrailerPlayerView(trailer: $0) }
        .confirmationDialog("Remove \(current.title) from your library?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove from library", role: .destructive) {
                Task {
                    do { try await model.removeTitle(id: current.id); onClose() }
                    catch { model.presentedError = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: Parts

    /// The film's still behind the top of the card, fading into it.
    private var backdrop: some View {
        ZStack {
            CachedAsyncImage(url: current.backdropURL ?? current.posterURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.clear
            }
            LinearGradient(
                stops: [
                    .init(color: SlatePalette.surface.opacity(0.96), location: 0),
                    .init(color: SlatePalette.surface.opacity(0.79), location: 0.38),
                    .init(color: SlatePalette.surface.opacity(0.38), location: 0.68),
                    .init(color: SlatePalette.surface.opacity(0.22), location: 1),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.12),
                    .init(color: SlatePalette.surface.opacity(0.42), location: 0.48),
                    .init(color: SlatePalette.surface.opacity(0.92), location: 0.82),
                    .init(color: SlatePalette.surface, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(colors: [SlatePalette.accent.opacity(0.13), .clear], center: .topTrailing, startRadius: 0, endRadius: 260)
        }
        .frame(height: 336)
        .clipped()
        .allowsHitTesting(false)
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(SlatePalette.text.opacity(0.75))
                .frame(width: 44, height: 44)
                .background(SlatePalette.background.opacity(0.7), in: .circle)
                .overlay { Circle().stroke(SlatePalette.border, lineWidth: 1) }
        }
        .buttonStyle(SlatePressStyle())
        .padding(12)
        .accessibilityLabel("Close title details")
    }

    private var facts: some View {
        FlowLayout(spacing: 8) {
            if let runtime = current.runtime, runtime > 0 {
                SlateMonoLabel(runtime >= 60 ? "\(runtime / 60)h \(runtime % 60)m" : "\(runtime)m", color: SlatePalette.text.opacity(0.85), size: 10)
            }
            if let year = current.year { SlateMonoLabel(year, size: 10) }
            ForEach((current.genres ?? []).prefix(2), id: \.id) { SlateMonoLabel($0.name, size: 10) }
        }
    }

    @ViewBuilder
    private var scores: some View {
        let imdb = current.imdbRating.map { String(format: "%.1f", $0) }
        let rt = current.rottenTomatoesScore.map { "\($0)%" }
        let mc = current.metacriticScore.map { "\($0)" }
        if imdb != nil || rt != nil || mc != nil {
            HStack(spacing: 8) {
                if let imdb { scoreChip("IMDb", imdb, tint: Color(red: 0.96, green: 0.77, blue: 0.09)) }
                if let rt { scoreChip("RT", rt, tint: Color(red: 0.98, green: 0.32, blue: 0.2)) }
                if let mc { scoreChip("MC", mc, tint: Color(red: 0.4, green: 0.8, blue: 0.2)) }
            }
            .padding(.top, 16)
        }
    }

    private func scoreChip(_ label: String, _ value: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(.black)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(tint, in: .rect(cornerRadius: 3))
            Text(value).font(.system(size: 11, design: .monospaced)).foregroundStyle(SlatePalette.text.opacity(0.85))
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(SlatePalette.background.opacity(0.55), in: .capsule)
        .overlay { Capsule().stroke(SlatePalette.border, lineWidth: 1) }
    }

    /// Up Next or the shelf it is on, a reaction, add to a list, a note,
    /// remove, share, where to watch and the trailer: the web's card actions.
    private var actions: some View {
        FlowLayout(spacing: 8) {
            Menu {
                ForEach([LibraryStatus.want, .watching, .watched]) { status in
                    Button { Task { _ = try? await model.setStatus(titleId: current.id, status: status) } } label: {
                        if status == current.status { Label(status.label, systemImage: "checkmark") } else { Text(status.label) }
                    }
                }
            } label: {
                pill(current.status.label, trailingIcon: "chevron.down", highlighted: true)
            }
            Menu {
                ratingButton(3, "Love")
                ratingButton(2, "Like")
                ratingButton(1, "Dislike")
                if current.rating != nil {
                    Divider()
                    ratingButton(nil, "Clear")
                }
            } label: {
                pill(ratingLabel, icon: ratingIcon, trailingIcon: "chevron.down")
            }
            Button { sheet = .lists } label: { pill("Add to list", icon: "text.badge.plus") }
                .buttonStyle(SlatePressStyle())
            Button { sheet = .note } label: { iconPill(current.review == nil ? "square.and.pencil" : "note.text") }
                .buttonStyle(SlatePressStyle())
                .accessibilityLabel(current.review == nil ? "Add note" : "Edit note")
            Button { confirmRemove = true } label: { iconPill("trash") }
                .buttonStyle(SlatePressStyle())
                .accessibilityLabel("Remove from library")
            ShareLink(
                item: titleShareURL(current.mediaType, current.tmdbId),
                subject: Text("\(current.title) · slate"),
                message: Text("Thought you might like \(current.title).")
            ) { pill("Share", icon: "square.and.arrow.up") }
            if let key = detail?.trailerKey {
                Button { trailer = TrailerPresentation(videoID: key, title: current.title) } label: { pill("Trailer", icon: "play.fill") }
                    .buttonStyle(SlatePressStyle())
            }
            if let providers = detail?.watchProviders, !providers.providers.isEmpty {
                Button { sheet = .providers } label: { providerPill(providers) }
                    .buttonStyle(SlatePressStyle())
                    .accessibilityLabel("Where to watch")
            }
        }
    }

    private func pill(_ label: String, icon: String? = nil, trailingIcon: String? = nil, highlighted: Bool = false) -> some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).font(.system(size: 12, weight: .medium)) }
            Text(label).font(.system(size: 13, weight: .medium))
            if let trailingIcon { Image(systemName: trailingIcon).font(.system(size: 9, weight: .bold)).opacity(0.7) }
        }
        .foregroundStyle(highlighted ? SlatePalette.accent : SlatePalette.text.opacity(0.85))
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(highlighted ? SlatePalette.accent.opacity(0.12) : SlatePalette.background.opacity(0.55), in: .capsule)
        .overlay { Capsule().stroke(highlighted ? SlatePalette.accent.opacity(0.35) : SlatePalette.border, lineWidth: 1) }
    }

    private func iconPill(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(SlatePalette.text.opacity(0.85))
            .frame(width: 38, height: 38)
            .background(SlatePalette.background.opacity(0.55), in: .circle)
            .overlay { Circle().stroke(SlatePalette.border, lineWidth: 1) }
    }

    private func providerPill(_ providers: TitleWatchProviders) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "tv").font(.system(size: 12, weight: .medium))
            ForEach(providers.providers.prefix(3)) { provider in
                CachedAsyncImage(url: provider.logoURL) { image in image.resizable().scaledToFill() } placeholder: { SlatePalette.placeholder }
                    .frame(width: 20, height: 20)
                    .clipShape(.rect(cornerRadius: 5))
            }
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).opacity(0.7)
        }
        .foregroundStyle(SlatePalette.text.opacity(0.85))
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(SlatePalette.background.opacity(0.55), in: .capsule)
        .overlay { Capsule().stroke(SlatePalette.border, lineWidth: 1) }
    }

    private var ratingLabel: String {
        switch current.rating {
        case 3: "Love"
        case 2: "Like"
        case 1: "Dislike"
        default: "Rate"
        }
    }

    private var ratingIcon: String {
        switch current.rating {
        case 3: "heart.fill"
        case 2: "hand.thumbsup.fill"
        case 1: "hand.thumbsdown.fill"
        default: "minus"
        }
    }

    private func ratingButton(_ value: Int?, _ label: String) -> some View {
        Button(label) { Task { _ = try? await model.setRating(titleId: current.id, rating: value) } }
    }

    private func people(_ label: String, _ people: [TitlePerson]) -> some View {
        Group {
            if !people.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SlateMonoLabel(label, size: 10)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(people.prefix(16)) { person in
                                Button { onNavigate(.person(person.id)) } label: {
                                    VStack(spacing: 6) {
                                        CachedAsyncImage(url: person.profileURL) { image in image.resizable().scaledToFill() } placeholder: { SlatePalette.placeholder }
                                            .frame(width: 52, height: 52)
                                            .clipShape(.rect(cornerRadius: 12))
                                        Text(person.name).font(.system(size: 10, weight: .medium)).foregroundStyle(SlatePalette.text).lineLimit(2)
                                        if let subtitle = person.subtitle {
                                            Text(subtitle).font(.system(size: 9)).foregroundStyle(SlatePalette.mutedText).lineLimit(1)
                                        }
                                    }
                                    .multilineTextAlignment(.center)
                                    .frame(width: 64)
                                }
                                .buttonStyle(SlatePressStyle())
                            }
                        }
                    }
                }
                .padding(.top, 28)
            }
        }
    }

    private func note(_ review: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SlateMonoLabel("Note", size: 10)
            Text(review).font(.system(size: 13)).lineSpacing(4).foregroundStyle(SlatePalette.text.opacity(0.75))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SlatePalette.placeholder.opacity(0.4), in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(SlatePalette.border, lineWidth: 1) }
        .padding(.top, 28)
    }

    private func recommendations(_ items: [TitleRecommendation]) -> some View {
        Group {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("If you liked \(current.title)…")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(SlatePalette.text)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(items.prefix(12)) { item in
                                Button {
                                    onNavigate(.catalog(CatalogTitle(
                                        tmdbId: item.tmdbId, mediaType: item.mediaType, title: item.title,
                                        originalTitle: item.originalTitle, overview: item.overview, posterPath: item.posterPath,
                                        backdropPath: item.backdropPath, releaseDate: item.releaseDate,
                                        tmdbRating: item.tmdbRating, saved: nil
                                    )))
                                } label: {
                                    LabeledPoster(url: item.posterURL, title: item.title, leading: nil, trailing: item.year)
                                        .frame(width: 84)
                                }
                                .buttonStyle(SlatePressStyle())
                            }
                        }
                    }
                }
                .padding(.top, 28)
            }
        }
    }

    private func load() async {
        #if DEBUG
        if SlatePreview.isOn { loading = false; return }
        #endif
        do {
            let loaded = try await model.titleDetail(id: title.id)
            withAnimation(.timingCurve(0.32, 0.72, 0, 1, duration: 0.28)) { detail = loaded }
        } catch {}
        loading = false
    }
}
