import PhotosUI
import SwiftUI
import UIKit

/// The profile: a page about your taste (`components/profile-taste.tsx`).
/// The Top 4's first backdrop heads it and stretches when pulled; on scroll
/// it gives way to a blurred bar. Hours and counts tick up once, the Top 4
/// are dealt in, and settings sit behind the gear.
struct ProfileView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var cards: TitleCardController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onOpenShelf: (Shelf) -> Void = { _ in }
    var onOpenSpace: () -> Void = {}
    var onOpenLists: () -> Void = {}
    var onSettings: () -> Void = {}
    var onFind: () -> Void = {}
    var onImport: () -> Void = {}

    @State private var heroMinY: CGFloat = 0
    @State private var region: CGRect = .zero
    @State private var opening: String?
    @State private var picking = false
    @State private var editing = false
    @State private var arrived = false

    private let heroHeight: CGFloat = 288

    var body: some View {
        let taste = model.taste
        let collapsed = heroMinY < -(heroHeight - 150)
        ZStack(alignment: .top) {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero(taste)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .scrollView).minY } action: { heroMinY = $0 }
                VStack(alignment: .leading, spacing: 0) {
                    identity(taste)
                    content(taste)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .padding(.bottom, 32)
        }
        .scrollDisabled(cards.presentation != nil)
        .ignoresSafeArea(edges: .top)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            region = CGRect(x: $0.minX, y: $0.minY, width: $0.width, height: max(0, $0.height - 12))
        }
        // Outside the scroll view, so it keeps clear of the status bar.
        collapsedBar(taste, shown: collapsed)
        }
        .background(SlatePalette.background)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.loadTaste() }
        .task {
            await model.loadTaste()
            arrive()
        }
        .sheet(isPresented: $picking) {
            TopPicker(initial: taste?.top.map(\.id) ?? [])
                .presentationDetents([.large])
        }
        .sheet(isPresented: $editing) {
            ProfileEditSheet(top: taste?.top ?? [], onEditTop: {
                editing = false
                // Let the edit sheet leave before the picker comes up.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(450))
                    picking = true
                }
            }, onMoreSettings: {
                editing = false
                onSettings()
            })
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    private func arrive() {
        guard !arrived else { return }
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.22)) { arrived = true }
        } else {
            withAnimation(.smooth(duration: 0.9)) { arrived = true }
        }
    }

    // MARK: Header

    private func hero(_ taste: ProfileTaste?) -> some View {
        // Pulling down stretches the backdrop; scrolling up drifts it at
        // half speed under the page.
        let pull = max(0, heroMinY)
        let drift = reduceMotion ? 0 : min(0, heroMinY) / 2
        let backdrop = taste?.top.first?.backdropURL
        return ZStack(alignment: .topTrailing) {
            // A fixed frame with the image laid over it, so a filled image
            // can't widen the page.
            Color.clear
                .frame(height: heroHeight + pull)
                .frame(maxWidth: .infinity)
                .overlay {
                    if let backdrop {
                        CachedAsyncImage(url: backdrop) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            SlatePalette.surface
                        }
                    } else {
                        DottedBackdrop()
                    }
                }
                .clipped()
                .offset(y: -pull - drift)
            LinearGradient(
                stops: [
                    .init(color: SlatePalette.background.opacity(0.15), location: 0),
                    .init(color: SlatePalette.background.opacity(0.35), location: 0.55),
                    .init(color: SlatePalette.background, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: heroHeight + pull)
            .offset(y: -pull)
            heroButtons(taste)
                .padding(.top, 56)
                .padding(.trailing, 16)
                .offset(y: -pull)
        }
        .frame(height: heroHeight)
        .accessibilityElement(children: .contain)
    }

    private func heroButtons(_ taste: ProfileTaste?) -> some View {
        HStack(spacing: 8) {
            if let url = publicURL, model.profile?.isPublic == true {
                ShareLink(item: url, subject: Text(shareSubject)) {
                    GlassIcon(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share your profile")
            }
            Button(action: onSettings) { GlassIcon(systemName: "gearshape") }
                .buttonStyle(SlatePressStyle())
                .accessibilityLabel("Settings")
                .accessibilityIdentifier("profile.settings")
        }
    }

    private func collapsedBar(_ taste: ProfileTaste?, shown: Bool) -> some View {
        HStack(spacing: 10) {
            ProfileAvatar(size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.profile?.displayName ?? "")
                    .font(.system(size: 16, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(SlatePalette.text)
                if let taste, taste.counts.watched > 0 {
                    Text("\(plural(taste.hours, "hour")) across \(plural(taste.counts.watched, "title"))")
                        .font(.system(size: 12))
                        .foregroundStyle(SlatePalette.mutedText)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            heroButtons(taste)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                if let backdrop = taste?.top.first?.backdropURL {
                    Color.clear.overlay {
                        CachedAsyncImage(url: backdrop) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
                    }
                    .clipped()
                    .blur(radius: 24)
                    .opacity(0.6)
                }
                Rectangle().fill(.ultraThinMaterial)
                SlatePalette.background.opacity(0.55)
            }
            .clipped()
            .ignoresSafeArea(edges: .top)
            .overlay(alignment: .bottom) { Rectangle().fill(SlatePalette.hairline).frame(height: 1) }
        }
        .opacity(shown ? 1 : 0)
        .offset(y: shown || reduceMotion ? 0 : -8)
        .allowsHitTesting(shown)
        .accessibilityHidden(!shown)
        .animation(.smooth(duration: 0.25), value: shown)
    }

    private func identity(_ taste: ProfileTaste?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ProfileAvatar(size: 88)
                .overlay { Circle().stroke(SlatePalette.background, lineWidth: 4) }
            VStack(alignment: .leading, spacing: 6) {
                Text(model.profile?.displayName ?? "")
                    .font(.system(size: 32, weight: .bold))
                    .tracking(-1.4)
                    .foregroundStyle(SlatePalette.text)
                    .accessibilityAddTraits(.isHeader)
                Text("@\(model.profile?.username ?? "")")
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(SlatePalette.mutedText)
                if let tagline = taste?.tagline {
                    Text(tagline)
                        .font(.system(size: 15))
                        .foregroundStyle(SlatePalette.text.opacity(0.88))
                        .padding(.top, 4)
                }
                HStack(spacing: 14) {
                    Label(isPublic ? "Public" : "Private", systemImage: isPublic ? "globe" : "lock")
                        .labelStyle(TightLabel())
                    if let joined { Text("Joined \(joined)") }
                }
                .font(.system(size: 13))
                .foregroundStyle(SlatePalette.mutedText)
                .padding(.top, 2)
            }
            HStack(spacing: 8) {
                Button { editing = true } label: {
                    Label("Edit profile", systemImage: "pencil")
                        .labelStyle(TightLabel())
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(SlatePalette.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(SlatePalette.surface, in: .rect(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).stroke(SlatePalette.border, lineWidth: 1) }
                }
                .buttonStyle(SlatePressStyle())
                .accessibilityIdentifier("profile.edit")
                if isPublic, let url = publicURL {
                    ShareLink(item: url, subject: Text(shareSubject)) {
                        primaryLabel("Share profile", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Button(action: onSettings) { primaryLabel("Make it public", systemImage: "globe") }
                        .buttonStyle(SlatePressStyle())
                }
            }
        }
        .padding(.top, -60)
        .rise(arrived, index: 0, reduceMotion: reduceMotion)
    }

    private func primaryLabel(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .labelStyle(TightLabel())
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(SlatePalette.onAccent)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(SlatePalette.accent, in: .rect(cornerRadius: 14))
    }

    // MARK: Sections

    @ViewBuilder
    private func content(_ taste: ProfileTaste?) -> some View {
        if let taste {
            let empty = taste.total == 0
            topFour(taste)
                .padding(.top, 32)
                .rise(arrived, index: 1, reduceMotion: reduceMotion)
            if empty {
                startCard
                    .padding(.top, 32)
                    .rise(arrived, index: 2, reduceMotion: reduceMotion)
            } else {
                hours(taste)
                    .padding(.top, 32)
                    .rise(arrived, index: 2, reduceMotion: reduceMotion)
                if !taste.watching.isEmpty {
                    watchingNow(taste.watching)
                        .padding(.top, 32)
                        .rise(arrived, index: 3, reduceMotion: reduceMotion)
                }
                if !taste.recent.isEmpty {
                    recent(taste.recent)
                        .padding(.top, 28)
                        .rise(arrived, index: 4, reduceMotion: reduceMotion)
                }
                if taste.counts.watched > 0 {
                    if !taste.genres.isEmpty {
                        GenreBars(taste: taste, grown: arrived)
                            .padding(.top, 36)
                            .rise(arrived, index: 5, reduceMotion: reduceMotion)
                    }
                    if let ratings = taste.ratings {
                        RatingSplit(ratings: ratings)
                            .padding(.top, 32)
                            .rise(arrived, index: 6, reduceMotion: reduceMotion)
                    }
                    YearBars(year: taste.year, grown: arrived)
                        .padding(.top, 32)
                        .rise(arrived, index: 7, reduceMotion: reduceMotion)
                }
                spaceLink(taste)
                    .padding(.top, 32)
                    .rise(arrived, index: 8, reduceMotion: reduceMotion)
            }
        } else if model.tasteFailed {
            Text("Your numbers didn't load. Pull down to try again.")
                .font(.system(size: 14))
                .foregroundStyle(SlatePalette.mutedText)
                .padding(.top, 32)
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 48)
        }
    }

    private func topFour(_ taste: ProfileTaste) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if taste.top.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Pick your Top 4")
                        .font(.system(size: 17, weight: .semibold))
                        .tracking(-0.3)
                        .foregroundStyle(SlatePalette.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("Four films or shows that say something about you. The first one becomes your backdrop.")
                        .font(.system(size: 14))
                        .foregroundStyle(SlatePalette.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                SectionHead(title: taste.topSuggested == true ? "Top 4 · picked for you" : "Top 4") {
                    Button(taste.topSuggested == true ? "Make it yours" : "Edit") { picking = true }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(SlatePalette.accent)
                        .accessibilityIdentifier("profile.top.edit")
                }
            }
            HStack(alignment: .top, spacing: 8) {
                ForEach(0..<4, id: \.self) { index in
                    if index < taste.top.count {
                        let poster = taste.top[index]
                        posterButton(poster, key: "top", corner: 10)
                            .accessibilityIdentifier("profile.top.\(index)")
                            .shadow(color: .black.opacity(0.35), radius: 12, y: 8)
                            .dealt(arrived, index: index, reduceMotion: reduceMotion)
                    } else {
                        Button { picking = true } label: {
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(
                                    index == taste.top.count ? SlatePalette.accent.opacity(0.55) : SlatePalette.text.opacity(0.14),
                                    style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                                )
                                .background(
                                    index == taste.top.count ? SlatePalette.accent.opacity(0.06) : .clear,
                                    in: .rect(cornerRadius: 10)
                                )
                                .aspectRatio(2 / 3, contentMode: .fit)
                                .overlay {
                                    Image(systemName: "plus")
                                        .font(.system(size: 18, weight: .medium))
                                        .foregroundStyle(index == taste.top.count ? SlatePalette.accent : SlatePalette.mutedText)
                                }
                        }
                        .buttonStyle(SlatePressStyle())
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Pick your number \(index + 1)")
                        .accessibilityIdentifier("profile.top.slot\(index)")
                    }
                }
            }
        }
    }

    private func hours(_ taste: ProfileTaste) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                (Text("\(arrived ? taste.hours : 0)")
                    .font(.system(size: 56, weight: .semibold))
                    .tracking(-3.4)
                 + Text(taste.hours == 1 ? " hour" : " hours")
                    .font(.system(size: 24, weight: .medium))
                    .tracking(-0.7)
                    .foregroundStyle(SlatePalette.mutedText))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(arrived ? taste.hours : 0)))
                    .foregroundStyle(SlatePalette.text)
                    .accessibilityLabel(plural(taste.hours, "hour") + " watched")
                if let line = hoursLine(taste) {
                    Text(line)
                        .font(.system(size: 14))
                        .foregroundStyle(SlatePalette.mutedText)
                }
            }
            HStack(spacing: 0) {
                countCell(taste.counts.watched, "Watched", first: true) { onOpenShelf(.watched) }
                countCell(taste.counts.watching, "Watching") { onOpenShelf(.watching) }
                countCell(taste.counts.upNext, "Up next") { onOpenShelf(.upNext) }
                countCell(taste.counts.lists, "Lists", action: onOpenLists)
            }
            .overlay(alignment: .top) { Rectangle().fill(SlatePalette.hairline).frame(height: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(SlatePalette.hairline).frame(height: 1) }
        }
    }

    private func hoursLine(_ taste: ProfileTaste) -> String? {
        var parts: [String] = []
        if taste.hours >= 24 { parts.append("About \(plural(Int((Double(taste.hours) / 24).rounded()), "day")) of watching.") }
        if taste.hoursThisYear > 0 { parts.append("\(plural(taste.hoursThisYear, "hour")) this year.") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private func countCell(_ value: Int, _ label: String, first: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(arrived ? value : 0)")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.9)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(arrived ? value : 0)))
                    .foregroundStyle(SlatePalette.text)
                Text(label)
                    .font(.system(size: 12))
                    .foregroundStyle(SlatePalette.mutedText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, first ? 0 : 12)
            .padding(.vertical, 16)
            .overlay(alignment: .leading) {
                if !first { Rectangle().fill(SlatePalette.hairline).frame(width: 1) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(SlatePressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value)")
        .accessibilityAddTraits(.isButton)
    }

    /// A rail of backdrops, each with a thin progress line and the next
    /// episode, that runs off the edge of the screen.
    private func watchingNow(_ items: [ProfileTaste.Poster]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead(title: "Watching now") { EmptyView() }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(items) { item in
                        Button { opening = "now-\(item.id)" } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Color.clear
                                    .aspectRatio(16 / 9, contentMode: .fit)
                                    .overlay {
                                        CachedAsyncImage(url: item.backdropURL ?? item.posterURL) { image in
                                            image.resizable().scaledToFill()
                                        } placeholder: {
                                            SlatePalette.placeholder
                                        }
                                    }
                                    .overlay(alignment: .bottom) {
                                        if let progress = item.progress {
                                            Rectangle().fill(.black.opacity(0.4))
                                                .frame(height: 3)
                                                .overlay(alignment: .leading) {
                                                    Rectangle().fill(SlatePalette.accent)
                                                        .scaleEffect(x: arrived ? progress : 0, anchor: .leading)
                                                }
                                        }
                                    }
                                    .clipShape(.rect(cornerRadius: 14))
                                    .overlay { RoundedRectangle(cornerRadius: 14).stroke(SlatePalette.text.opacity(0.08), lineWidth: 1) }
                                    .shadow(color: .black.opacity(0.3), radius: 12, y: 8)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(SlatePalette.text)
                                        .lineLimit(1)
                                    if let label = item.progressLabel {
                                        Text(label)
                                            .font(.system(size: 13))
                                            .foregroundStyle(SlatePalette.mutedText)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 2)
                            }
                            .containerRelativeFrame(.horizontal) { width, _ in min(272, width * 0.72) }
                        }
                        .buttonStyle(SlatePressStyle())
                        .accessibilityLabel([item.title, item.progressLabel].compactMap { $0 }.joined(separator: ", "))
                        .modifier(FrameReporter(active: opening == "now-\(item.id)") { frame in open(item, from: frame) })
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .padding(.horizontal, -16)
        }
    }

    private func recent(_ items: [ProfileTaste.Poster]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead(title: "Recently watched") {
                Button("All watched") { onOpenShelf(.watched) }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(SlatePalette.accent)
            }
            HStack(alignment: .top, spacing: 8) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 7) {
                        posterButton(item, key: "recent", corner: 8)
                        if item.rating == 3 || item.rating == 2 {
                            Label(item.rating == 3 ? "Loved" : "Liked", systemImage: item.rating == 3 ? "heart.fill" : "hand.thumbsup")
                                .labelStyle(TightLabel(spacing: 4, tint: SlatePalette.accent))
                                .font(.system(size: 11))
                                .foregroundStyle(SlatePalette.mutedText)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(items.count..<4, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity) }
            }
        }
    }

    private var startCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("0").font(.system(size: 40, weight: .semibold)).tracking(-2.4)
                Text("hours").font(.system(size: 18, weight: .medium))
            }
            .foregroundStyle(SlatePalette.mutedText.opacity(0.6))
            Text("Mark something as watched and your hours, genres and year start filling in here.")
                .font(.system(size: 14))
                .foregroundStyle(SlatePalette.mutedText)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(action: onImport) {
                    Text("Import history")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(SlatePalette.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(SlatePalette.background, in: .rect(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).stroke(SlatePalette.border, lineWidth: 1) }
                }
                .buttonStyle(SlatePressStyle())
                Button(action: onFind) {
                    Text("Find a title")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(SlatePalette.onAccent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(SlatePalette.accent, in: .rect(cornerRadius: 14))
                }
                .buttonStyle(SlatePressStyle())
            }
        }
        .padding(18)
        .background(SlatePalette.surface, in: .rect(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).stroke(SlatePalette.border, lineWidth: 1) }
    }

    private func spaceLink(_ taste: ProfileTaste) -> some View {
        Button { onOpenShelf(.all) } label: {
            HStack(spacing: 14) {
                HStack(spacing: 3) {
                    ForEach(Array((taste.recent + taste.top).prefix(3))) { poster in
                        PosterImage(url: poster.posterURL, title: "", corner: 4)
                            .frame(width: 18)
                    }
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Browse the whole slate")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(SlatePalette.text)
                    Text("All \(plural(taste.total, "title")) in your Library")
                        .font(.system(size: 13))
                        .foregroundStyle(SlatePalette.mutedText)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SlatePalette.mutedText)
            }
            .padding(16)
            .background(SlatePalette.surface, in: .rect(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).stroke(SlatePalette.border, lineWidth: 1) }
        }
        .buttonStyle(SlatePressStyle())
        .accessibilityIdentifier("profile.space")
    }

    // MARK: Opening titles

    private func posterButton(_ poster: ProfileTaste.Poster, key: String, corner: CGFloat, label: String? = nil) -> some View {
        let id = "\(key)-\(poster.id)"
        return Button { opening = id } label: {
            PosterImage(url: poster.posterURL, title: poster.title, corner: corner)
        }
        .buttonStyle(SlatePressStyle())
        .modifier(FrameReporter(active: opening == id) { frame in open(poster, from: frame) })
        .accessibilityLabel(label ?? poster.title)
    }

    private func open(_ poster: ProfileTaste.Poster, from frame: CGRect) {
        opening = nil
        guard let title = model.titles.first(where: { $0.id == poster.id }) else { return }
        cards.present(title, anchor: frame, region: region)
    }

    // MARK: Words

    private var isPublic: Bool { model.profile?.isPublic == true }

    private var publicURL: URL? {
        model.profile.flatMap { URL(string: "https://www.s1ate.space/u/\($0.username)") }
    }

    private var shareSubject: String { "\(model.profile?.displayName ?? "My") slate" }

    private var joined: String? {
        guard let created = model.profile?.createdAt else { return nil }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = parser.date(from: created) ?? ISO8601DateFormatter().date(from: created) else { return nil }
        let format = DateFormatter()
        format.dateFormat = "MMMM yyyy"
        return format.string(from: date)
    }
}

private func plural(_ n: Int, _ one: String) -> String {
    "\(n.formatted()) \(n == 1 ? one : one + "s")"
}

// MARK: - Pieces

private struct SectionHead<Aside: View>: View {
    let title: String
    @ViewBuilder let aside: () -> Aside

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(SlatePalette.mutedText)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            aside()
        }
    }
}

private struct GlassIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(SlatePalette.text)
            .frame(width: 44, height: 44)
            .background(.ultraThinMaterial, in: .circle)
            .overlay { Circle().stroke(SlatePalette.text.opacity(0.14), lineWidth: 1) }
    }
}

private struct TightLabel: LabelStyle {
    var spacing: CGFloat = 6
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: spacing) {
            if let tint {
                configuration.icon.foregroundStyle(tint).imageScale(.small)
            } else {
                configuration.icon.imageScale(.small)
            }
            configuration.title
        }
    }
}

private struct ProfileAvatar: View {
    @EnvironmentObject private var model: AppModel
    let size: CGFloat

    var body: some View {
        let initial = String(model.profile?.displayName.first ?? "S").uppercased()
        Group {
            if let data = model.avatarData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                CachedAsyncImage(url: model.profile?.avatarUrl) { $0.resizable().scaledToFill() } placeholder: {
                    ZStack {
                        SlatePalette.accent.opacity(0.15)
                        Text(initial)
                            .font(.system(size: size * 0.34, weight: .semibold))
                            .foregroundStyle(SlatePalette.accent)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .background(SlatePalette.surface)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}

private struct PosterImage: View {
    let url: URL?
    let title: String
    let corner: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: corner)
            .fill(SlatePalette.placeholder)
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay(alignment: .bottomLeading) {
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(SlatePalette.mutedText)
                    .padding(6)
            }
            .overlay {
                CachedAsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.22))) {
                    $0.resizable().scaledToFill()
                } placeholder: { Color.clear }
            }
            .clipShape(.rect(cornerRadius: corner))
            .overlay { RoundedRectangle(cornerRadius: corner).stroke(SlatePalette.text.opacity(0.08), lineWidth: 1) }
    }
}

/// The empty header: a faint grid of mint dots.
private struct DottedBackdrop: View {
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 14
            var y: CGFloat = step / 2
            while y < size.height {
                var x: CGFloat = step / 2
                while x < size.width {
                    context.fill(Path(ellipseIn: CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5)), with: .color(SlatePalette.accent.opacity(0.14)))
                    x += step
                }
                y += step
            }
        }
        .background(SlatePalette.surface)
    }
}

/// Top genres as bars; dragging along them steps through the rows with a tick.
private struct GenreBars: View {
    let taste: ProfileTaste
    let grown: Bool
    @State private var scrubbed: Int?
    @State private var rowHeight: CGFloat = 34

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHead(title: "What you watch") {
                Text("\(plural(taste.films, "film")), \(plural(taste.shows, "show"))")
                    .font(.system(size: 12))
                    .foregroundStyle(SlatePalette.mutedText)
            }
            VStack(spacing: 0) {
                ForEach(Array(taste.genres.enumerated()), id: \.element.name) { index, genre in
                    row(index, genre)
                }
            }
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        let index = Int(value.location.y / rowHeight)
                        scrubbed = min(max(0, index), taste.genres.count - 1)
                    }
                    .onEnded { _ in scrubbed = nil }
            )
            .sensoryFeedback(.selection, trigger: scrubbed) { _, new in new != nil }
        }
    }

    private func row(_ index: Int, _ genre: ProfileTaste.GenreShare) -> some View {
        let lead = taste.genres.first?.share ?? 1
        let active = scrubbed == index
        return HStack(spacing: 10) {
            Text(genre.name)
                .font(.system(size: 14, weight: active ? .semibold : .regular))
                .foregroundStyle(SlatePalette.text)
                .frame(width: 84, alignment: .leading)
                .lineLimit(1)
            Capsule().fill(SlatePalette.text.opacity(0.06))
                .frame(height: 10)
                .overlay(alignment: .leading) {
                    Capsule().fill(SlatePalette.accent.opacity(index == 0 || active ? 1 : 0.62 - Double(index) * 0.1))
                        .scaleEffect(x: grown ? genre.share / lead : 0, anchor: .leading)
                        .animation(.smooth(duration: 0.7).delay(0.2 + Double(index) * 0.035), value: grown)
                }
            Text("\(Int((genre.share * 100).rounded()))%")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(active ? SlatePalette.text : SlatePalette.mutedText)
                .frame(width: 36, alignment: .trailing)
        }
        .frame(height: 34)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowHeight = max(1, $0) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(genre.name), \(Int((genre.share * 100).rounded())) percent")
    }
}

private struct RatingSplit: View {
    let ratings: ProfileTaste.Ratings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead(title: "How you rate") {
                Text(ratings.verdict)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(SlatePalette.accent)
            }
            GeometryReader { proxy in
                let gaps: CGFloat = 6
                let width = max(0, proxy.size.width - gaps)
                HStack(spacing: 3) {
                    segment("Loved", ratings.loved, width, fill: SlatePalette.accent, ink: SlatePalette.onAccent, weight: .semibold)
                    segment("Liked", ratings.liked, width, fill: SlatePalette.accent.opacity(0.38), ink: SlatePalette.text, weight: .medium)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(SlatePalette.text.opacity(0.1))
                        .frame(width: width * ratings.disliked)
                }
                .clipShape(.rect(cornerRadius: 10))
            }
            .frame(height: 36)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Loved \(percent(ratings.loved)), liked \(percent(ratings.liked)), disliked \(percent(ratings.disliked))")
            Text("\(ratings.disliked > 0 ? "Disliked \(percent(ratings.disliked)). " : "")From \(plural(ratings.rated, "rating")).")
                .font(.system(size: 12))
                .foregroundStyle(SlatePalette.mutedText)
        }
    }

    private func segment(_ label: String, _ share: Double, _ width: CGFloat, fill: Color, ink: Color, weight: Font.Weight) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(fill)
            .frame(width: width * share)
            .overlay(alignment: .leading) {
                if share >= 0.18 {
                    Text("\(label) \(percent(share))")
                        .font(.system(size: 12, weight: weight))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                        .padding(.leading, 10)
                }
            }
    }

    private func percent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }
}

private struct YearBars: View {
    let year: ProfileTaste.Year
    let grown: Bool

    var body: some View {
        let most = max(1, year.months.max() ?? 1)
        let current = Calendar(identifier: .gregorian).component(.month, from: .now) - 1
        VStack(alignment: .leading, spacing: 12) {
            SectionHead(title: String(year.year)) {
                Text("\(year.total) watched")
                    .font(.system(size: 12))
                    .foregroundStyle(SlatePalette.mutedText)
            }
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(0..<12, id: \.self) { index in
                    let count = index < year.months.count ? year.months[index] : 0
                    RoundedRectangle(cornerRadius: 3)
                        .fill(count == 0 ? SlatePalette.text.opacity(0.06) : index == current ? SlatePalette.accent : SlatePalette.accent.opacity(0.32))
                        .frame(height: 64)
                        .scaleEffect(y: grown ? (count == 0 ? 0.05 : Double(count) / Double(most)) : 0.02, anchor: .bottom)
                        .animation(.smooth(duration: 0.7).delay(0.2 + Double(index) * 0.035), value: grown)
                }
            }
            .frame(height: 64)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Titles watched each month of \(String(year.year)): \(year.months.map(String.init).joined(separator: ", "))")
            HStack(spacing: 5) {
                ForEach(Array(["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"].enumerated()), id: \.offset) { _, letter in
                    Text(letter)
                        .font(.system(size: 10))
                        .foregroundStyle(SlatePalette.mutedText)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Motion

private extension View {
    /// Sections rise in 40 ms apart from 45% opacity, never from nothing.
    func rise(_ arrived: Bool, index: Int, reduceMotion: Bool) -> some View {
        opacity(arrived ? 1 : 0.45)
            .offset(y: arrived || reduceMotion ? 0 : 10)
            .animation(
                reduceMotion ? .easeOut(duration: 0.22) : .smooth(duration: 0.42).delay(Double(index) * 0.04),
                value: arrived
            )
    }

    /// The Top 4 are dealt in one by one with a slight tilt that settles.
    func dealt(_ arrived: Bool, index: Int, reduceMotion: Bool) -> some View {
        opacity(arrived ? 1 : 0)
            .offset(y: arrived || reduceMotion ? 0 : 18)
            .rotationEffect(.degrees(arrived || reduceMotion ? 0 : (index.isMultiple(of: 2) ? -2 : 2)))
            .scaleEffect(arrived || reduceMotion ? 1 : 0.94)
            .animation(
                reduceMotion ? .easeOut(duration: 0.22) : .spring(response: 0.55, dampingFraction: 0.68).delay(0.12 + Double(index) * 0.07),
                value: arrived
            )
            .sensoryFeedback(.impact(weight: .light, intensity: 0.6), trigger: arrived) { _, new in new && index == 0 }
    }
}

// MARK: - Top 4 picker

/// Choose the Top 4 (`components/profile-top-picker.tsx`): a title drops into
/// the next free slot, or the slot picked first; two picked slots swap.
private struct TopPicker: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let initial: [String]
    @State private var slots: [String] = []
    @State private var selected: Int?
    @State private var query = ""
    @State private var saving = false

    var body: some View {
        let byId = Dictionary(model.titles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("The first one becomes your backdrop. Tap two picks to swap them.")
                        .font(.system(size: 14))
                        .foregroundStyle(SlatePalette.mutedText)
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(0..<4, id: \.self) { index in
                            slot(index, title: index < slots.count ? byId[slots[index]] : nil)
                        }
                    }
                    .sensoryFeedback(.impact(weight: .light), trigger: slots)
                    TextField("Find a title on your slate", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(SlatePalette.surface, in: .rect(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).stroke(SlatePalette.border, lineWidth: 1) }
                    candidates
                }
                .padding(20)
            }
            .background(SlatePalette.background)
            .navigationTitle("Your Top 4")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving" : "Save") { save() }
                        .disabled(saving || slots == initial)
                        .accessibilityIdentifier("picker.save")
                }
            }
        }
        .onAppear { slots = initial }
    }

    private func slot(_ index: Int, title: SlateTitle?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { tapSlot(index) } label: {
                Group {
                    if let title {
                        PosterImage(url: title.posterURL, title: title.title, corner: 10)
                            .id(title.id)
                            .transition(.scale(scale: 0.86).combined(with: .opacity))
                    } else {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(
                                index == slots.count ? SlatePalette.accent.opacity(0.55) : SlatePalette.text.opacity(0.14),
                                style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                            )
                            .aspectRatio(2 / 3, contentMode: .fit)
                    }
                }
                .overlay {
                    if selected == index { RoundedRectangle(cornerRadius: 10).stroke(SlatePalette.accent, lineWidth: 2) }
                }
                .offset(y: selected == index ? -6 : 0)
            }
            .buttonStyle(SlatePressStyle())
            // On the slot itself, so the remove button below keeps its own.
            .accessibilityLabel(title.map { "Number \(index + 1): \($0.title)" } ?? "Number \(index + 1), empty")
            .accessibilityIdentifier("picker.slot\(index)")
            .overlay(alignment: .topTrailing) {
                if let title {
                    Button { remove(index) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(SlatePalette.text)
                            .frame(width: 26, height: 26)
                            .background(SlatePalette.background, in: .circle)
                            .overlay { Circle().stroke(SlatePalette.border, lineWidth: 1) }
                    }
                    .offset(x: 7, y: -7)
                    .accessibilityLabel("Remove \(title.title)")
                    .accessibilityIdentifier("picker.remove\(index)")
                }
            }
            Text(String(format: "%02d", index + 1))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(SlatePalette.mutedText)
        }
        .frame(maxWidth: .infinity)
        .animation(.spring(response: 0.42, dampingFraction: 0.62), value: slots)
        .animation(.smooth(duration: 0.2), value: selected)
    }

    private var candidates: some View {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        let order: [LibraryStatus: Int] = [.watched: 0, .watching: 1, .want: 2, .dropped: 3]
        let shown = model.titles
            .filter { $0.status != .dropped && (needle.isEmpty || $0.title.lowercased().contains(needle)) }
            .sorted { (order[$0.status] ?? 3) < (order[$1.status] ?? 3) }
            .prefix(120)
        return Group {
            if shown.isEmpty {
                Text(model.titles.isEmpty
                     ? "Add a few titles to your slate first, then pick your favourites here."
                     : "Nothing on your slate matches that.")
                    .font(.system(size: 14))
                    .foregroundStyle(SlatePalette.mutedText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(Array(shown)) { title in
                        let picked = slots.firstIndex(of: title.id)
                        Button { choose(title.id) } label: {
                            PosterImage(url: title.posterURL, title: title.title, corner: 8)
                                .opacity(picked == nil ? 1 : 0.45)
                                .overlay(alignment: .topLeading) {
                                    if let picked {
                                        Text("\(picked + 1)")
                                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(SlatePalette.onAccent)
                                            .frame(minWidth: 22, minHeight: 22)
                                            .background(SlatePalette.accent, in: .capsule)
                                            .padding(5)
                                    }
                                }
                        }
                        .buttonStyle(SlatePressStyle())
                        .accessibilityLabel(picked.map { "\(title.title), number \($0 + 1)" } ?? title.title)
                        .accessibilityIdentifier("picker.title")
                    }
                }
            }
        }
    }

    private func choose(_ id: String) {
        var next = slots
        if let selected {
            if let at = next.firstIndex(of: id) {
                next.swapAt(at, selected)
            } else {
                next[selected] = id
            }
            self.selected = nil
        } else if let at = next.firstIndex(of: id) {
            next.remove(at: at)
        } else if next.count < 4 {
            next.append(id)
        } else {
            SlateToasts.shared.show("Your Top 4 is full. Tap a slot to replace it.")
            return
        }
        slots = next
    }

    private func tapSlot(_ index: Int) {
        guard index < slots.count else { selected = nil; return }
        if let selected, selected != index {
            slots.swapAt(index, selected)
            self.selected = nil
        } else {
            selected = selected == index ? nil : index
        }
    }

    private func remove(_ index: Int) {
        slots.remove(at: index)
        selected = nil
    }

    private func save() {
        saving = true
        Task {
            do {
                try await model.setTopTitles(slots)
                dismiss()
            } catch {
                SlateToasts.shared.show("Your Top 4 didn't save. Try again.", error: true)
            }
            saving = false
        }
    }
}

/// Edit profile (`components/profile-edit-sheet.tsx`): everything the profile
/// shows about you in one sheet that looks like the profile. Name, handle,
/// privacy and the backdrop save together with Save; the photo saves as soon
/// as it is picked; the backdrop is one of your Top 4, moved to first; the
/// Top 4 opens its picker. Appearance and account stay in settings.
private struct ProfileEditSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let top: [ProfileTaste.Poster]
    let onEditTop: () -> Void
    let onMoreSettings: () -> Void

    @State private var name = ""
    @State private var handle = ""
    @State private var isPublic = false
    @State private var backdropId: String?
    @State private var photo: PhotosPickerItem?
    @State private var uploading = false
    @State private var saving = false

    private var cleanName: String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    private var nameValid: Bool { (2...60).contains(cleanName.count) }
    private var handleValid: Bool {
        handle.range(of: "^[a-z0-9][a-z0-9-]{2,29}$", options: .regularExpression) != nil
    }
    private var backdropChanged: Bool { backdropId != nil && backdropId != top.first?.id }
    private var changed: Bool {
        guard let profile = model.profile else { return false }
        return cleanName != profile.displayName || handle != profile.username
            || isPublic != profile.isPublic || backdropChanged
    }
    private var backdrops: [ProfileTaste.Poster] { top.filter { $0.backdropURL != nil } }
    private var hero: ProfileTaste.Poster? { top.first { $0.id == backdropId } ?? top.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    preview
                    VStack(alignment: .leading, spacing: 20) {
                        field("Name") {
                            TextField("", text: $name)
                                .textContentType(.name)
                                .accessibilityIdentifier("edit.name")
                        } note: {
                            nameValid ? nil : Text("Use 2 to 60 characters.").foregroundStyle(SlatePalette.danger)
                        }
                        field("Handle") {
                            HStack(spacing: 2) {
                                Text("@").foregroundStyle(SlatePalette.mutedText)
                                TextField("", text: $handle)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .onChange(of: handle) { _, value in
                                        let clean = value.lowercased().filter { $0.isLetter && $0.isASCII || $0.isNumber || $0 == "-" }
                                        if clean != value { handle = clean }
                                    }
                                    .accessibilityIdentifier("edit.handle")
                            }
                            .font(.system(size: 16, design: .monospaced))
                        } note: {
                            handleValid
                                ? Text("s1ate.space/u/\(handle)").foregroundStyle(SlatePalette.mutedText)
                                : Text("Use 3 to 30 lowercase letters, numbers or hyphens.").foregroundStyle(SlatePalette.danger)
                        }
                        if backdrops.count > 1 { backdropPicker }
                        topRow
                        publicRow
                        Button("More settings: appearance, account", action: onMoreSettings)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(SlatePalette.accent)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 32)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(SlatePalette.background)
            .navigationTitle("Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving" : "Save") { Task { await save() } }
                        .fontWeight(.semibold)
                        .disabled(!changed || !nameValid || !handleValid || saving)
                        .accessibilityIdentifier("edit.save")
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .onAppear {
            name = model.profile?.displayName ?? ""
            handle = model.profile?.username ?? ""
            isPublic = model.profile?.isPublic ?? false
            backdropId = top.first?.id
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task { await upload(item) }
        }
    }

    /// The header as it will look: the chosen backdrop with your photo on it.
    private var preview: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: 120)
                .frame(maxWidth: .infinity)
                .overlay {
                    if let url = hero?.backdropURL {
                        CachedAsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { SlatePalette.surface }
                    } else {
                        SlatePalette.surface
                    }
                }
                .clipped()
                .overlay {
                    LinearGradient(colors: [.clear, SlatePalette.background.opacity(0.2), SlatePalette.background],
                                   startPoint: .top, endPoint: .bottom)
                }
            PhotosPicker(selection: $photo, matching: .images) {
                ProfileAvatar(size: 88)
                    .overlay { Circle().stroke(SlatePalette.background, lineWidth: 4) }
                    .overlay {
                        if uploading {
                            Circle().fill(.black.opacity(0.45))
                            ProgressView().tint(.white)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(SlatePalette.background)
                            .frame(width: 32, height: 32)
                            .background(SlatePalette.text, in: .circle)
                            .overlay { Circle().stroke(SlatePalette.background, lineWidth: 4) }
                            .offset(x: 4, y: 4)
                    }
            }
            .disabled(uploading)
            .accessibilityLabel("Change profile photo")
            .padding(.top, -48)
            .padding(.leading, 16)
        }
    }

    private func field<Input: View>(
        _ label: String,
        @ViewBuilder input: () -> Input,
        note: () -> Text?
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(SlatePalette.mutedText)
            input()
                .font(.system(size: 16))
                .foregroundStyle(SlatePalette.text)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(SlatePalette.surface, in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).stroke(SlatePalette.border, lineWidth: 1) }
            if let note = note() {
                note.font(.system(size: 12)).lineLimit(1)
            }
        }
    }

    private var backdropPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Backdrop")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(SlatePalette.mutedText)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(backdrops) { poster in
                        let chosen = poster.id == backdropId
                        Button { backdropId = poster.id } label: {
                            Color.clear
                                .frame(width: 144, height: 81)
                                .overlay {
                                    CachedAsyncImage(url: poster.backdropURL) { $0.resizable().scaledToFill() } placeholder: { SlatePalette.placeholder }
                                }
                                .clipShape(.rect(cornerRadius: 10))
                                .opacity(chosen ? 1 : 0.7)
                                .padding(3)
                                .overlay {
                                    if chosen { RoundedRectangle(cornerRadius: 12).stroke(SlatePalette.accent, lineWidth: 2) }
                                }
                        }
                        .buttonStyle(SlatePressStyle())
                        .accessibilityLabel("Use \(poster.title) as your backdrop")
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .padding(.horizontal, -16)
            Text("From your Top 4. The one you choose moves to first.")
                .font(.system(size: 12))
                .foregroundStyle(SlatePalette.mutedText)
        }
    }

    private var topRow: some View {
        Button(action: onEditTop) {
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    ForEach(0..<4, id: \.self) { index in
                        if index < top.count {
                            PosterImage(url: top[index].posterURL, title: "", corner: 6).frame(width: 32)
                        } else {
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(SlatePalette.text.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                                .frame(width: 32, height: 48)
                        }
                    }
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Top 4")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(SlatePalette.text)
                    Text(top.isEmpty ? "Pick four titles" : top.map(\.title).joined(separator: ", "))
                        .font(.system(size: 13))
                        .foregroundStyle(SlatePalette.mutedText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SlatePalette.mutedText)
            }
            .padding(12)
            .background(SlatePalette.surface, in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).stroke(SlatePalette.border, lineWidth: 1) }
        }
        .buttonStyle(SlatePressStyle())
        .disabled(saving)
        .accessibilityIdentifier("edit.top")
    }

    private var publicRow: some View {
        Toggle(isOn: $isPublic) {
            HStack(spacing: 12) {
                Image(systemName: isPublic ? "globe" : "lock")
                    .font(.system(size: 15))
                    .foregroundStyle(SlatePalette.mutedText)
                    .frame(width: 36, height: 36)
                    .background(SlatePalette.fill, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Public profile")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(SlatePalette.text)
                    Text(isPublic ? "Anyone with the link can see it." : "Only you can see it.")
                        .font(.system(size: 13))
                        .foregroundStyle(SlatePalette.mutedText)
                }
            }
        }
        .tint(SlatePalette.accent)
        .padding(12)
        .background(SlatePalette.surface, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(SlatePalette.border, lineWidth: 1) }
        .accessibilityIdentifier("edit.public")
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            try await model.updateProfile(displayName: cleanName, username: handle, isPublic: isPublic)
            if backdropChanged, let backdropId {
                try await model.setTopTitles([backdropId] + top.map(\.id).filter { $0 != backdropId })
            }
            dismiss()
        } catch {
            model.presentedError = error.localizedDescription
        }
    }

    private func upload(_ item: PhotosPickerItem) async {
        uploading = true
        defer { uploading = false; photo = nil }
        do {
            guard let source = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: source),
                  let data = image.slateAvatarJPEG() else {
                throw APIClientError.invalidResponse
            }
            try await model.uploadAvatar(data: data, mime: "image/jpeg")
        } catch {
            model.presentedError = error.localizedDescription
        }
    }
}
