import SwiftUI

/// Space (`components/spatial-poster-grid.tsx`): every poster of the shelf on
/// one canvas that repeats in every direction. Drag to wander, pinch to step
/// back; posters swell as they near the middle, like a lens over the wall.
/// Tapping one brings it to the middle and opens its card.
///
/// Drawn to stay smooth under a finger: the posters sit on one layer that is
/// moved as a whole, so a drag changes one offset, not every poster; the set
/// of posters changes only when a whole column or row scrolls past; and the
/// lens is worked out while drawing (`visualEffect`), not by rebuilding views.
struct LibrarySpaceView: View {
    let titles: [SlateTitle]
    /// The title tapped, once it has been brought to its place, and where the
    /// poster then is on screen.
    let onOpen: (SlateTitle, CGRect?) -> Void
    /// Where the open card needs room: the poster is framed to one side of it.
    var framesForCard: CardRoom = .none

    enum CardRoom { case none, right }

    // The web's geometry: a 142 × 213 poster every 206 pt across, 286 pt down.
    private let posterSize = CGSize(width: 142, height: 213)
    private let columnGap: CGFloat = 206
    private let rowGap: CGFloat = 286

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGSize = .zero
    @State private var dragStart: CGSize?
    @State private var scale: CGFloat = 0.7
    @State private var pinchStart: CGFloat?

    private var columns: Int { min(8, max(4, Int(ceil(sqrt(Double(titles.count) * 1.35))))) }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let frame = proxy.frame(in: .global)
            let stepX = columnGap * scale
            let stepY = rowGap * scale
            // The column and row now at the middle; the set of posters drawn
            // only changes when these do.
            let column0 = Int((-offset.width / stepX).rounded(.down))
            let row0 = Int((-offset.height / stepY).rounded(.down))
            let spanX = Int(ceil(size.width / stepX / 2)) + 1
            let spanY = Int(ceil(size.height / stepY / 2)) + 1
            let lens = Lens(center: CGPoint(x: frame.midX, y: frame.midY), reach: max(size.width, size.height) * 0.62)

            ZStack(alignment: .topLeading) {
                ForEach(cells(column0: column0, row0: row0, spanX: spanX, spanY: spanY), id: \.key) { cell in
                    let title = titles[cell.index]
                    Button { open(title, at: cell, stepX: stepX, stepY: stepY, in: frame) } label: {
                        SpacePoster(title: title, size: posterSize)
                    }
                    .buttonStyle(SlatePressStyle())
                    .scaleEffect(scale)
                    .visualEffect { content, geometry in
                        let focus = lens.focus(of: geometry.frame(in: .global))
                        return content
                            .scaleEffect(0.5 + 0.76 * focus)
                            .opacity(0.55 + 0.45 * min(1, focus * 1.6))
                    }
                    .position(
                        x: size.width / 2 + CGFloat(cell.column) * stepX + (cell.row.isMultiple(of: 2) ? 0 : stepX / 2),
                        y: size.height / 2 + CGFloat(cell.row) * stepY
                    )
                }
            }
            .frame(width: size.width, height: size.height)
            .offset(offset)
            .frame(width: size.width, height: size.height)
            .clipped()
            .background {
                RadialGradient(
                    colors: [SlatePalette.accent.opacity(0.07), .clear],
                    center: .center,
                    startRadius: 0,
                    endRadius: max(size.width, size.height) * 0.6
                )
            }
            .contentShape(.rect)
            .gesture(pan.simultaneously(with: pinch))
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .slatePerfOpen)) { _ in
                if let cell = cells(column0: column0, row0: row0, spanX: 0, spanY: 0).first {
                    open(titles[cell.index], at: cell, stepX: stepX, stepY: stepY, in: frame)
                }
            }
            #endif
        }
        .overlay {
            if titles.isEmpty {
                SlateEmptyMessage(title: "No titles match", message: "Try another filter or search.")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Space view")
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .slatePerfPan)) { _ in
            // A finger dragging diagonally for three seconds, a step a frame.
            Task { @MainActor in
                for _ in 0..<180 {
                    offset.width -= 7
                    offset.height -= 4
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
        }
        #endif
    }

    /// How near the middle a poster is, from 0 at the edge of reach to 1.
    private struct Lens: Sendable {
        let center: CGPoint
        let reach: CGFloat

        func focus(of frame: CGRect) -> CGFloat {
            let distance = hypot(frame.midX - center.x, frame.midY - center.y)
            return max(0, 1 - distance / reach)
        }
    }

    private struct Cell {
        let key: String
        let index: Int
        let column: Int
        let row: Int
    }

    /// The posters around the middle. Every place on the wall holds a title:
    /// the shelf runs on from one place to the next and starts again at the
    /// end, so no gap opens where a short last row would leave one.
    private func cells(column0: Int, row0: Int, spanX: Int, spanY: Int) -> [Cell] {
        guard !titles.isEmpty else { return [] }
        let count = titles.count
        var result: [Cell] = []
        result.reserveCapacity((spanX * 2 + 1) * (spanY * 2 + 1))
        for row in (row0 - spanY)...(row0 + spanY) {
            for column in (column0 - spanX)...(column0 + spanX) {
                let index = ((row * columns + column) % count + count) % count
                result.append(Cell(key: "\(row):\(column)", index: index, column: column, row: row))
            }
        }
        return result
    }

    /// Brings a tapped poster to the middle (or to the left of the card on a
    /// wide screen), then opens it.
    private func open(_ title: SlateTitle, at cell: Cell, stepX: CGFloat, stepY: CGFloat, in frame: CGRect) {
        let x = CGFloat(cell.column) * stepX + (cell.row.isMultiple(of: 2) ? 0 : stepX / 2)
        let y = CGFloat(cell.row) * stepY
        let shift: CGFloat = framesForCard == .right ? 220 : 0
        let target = CGSize(width: -x - shift, height: -y)
        // Framed in the middle, the poster is at its largest under the lens.
        let size = CGSize(width: posterSize.width * scale * 1.26, height: posterSize.height * scale * 1.26)
        let anchor = CGRect(
            x: frame.midX - shift - size.width / 2, y: frame.midY - size.height / 2,
            width: size.width, height: size.height
        )
        if reduceMotion {
            offset = target
            onOpen(title, anchor)
            return
        }
        // The web's camera spring (stiffness 105, damping 22, mass 0.9).
        withAnimation(.interpolatingSpring(mass: 0.9, stiffness: 105, damping: 22)) { offset = target }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) { onOpen(title, anchor) }
    }

    private var pan: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let start = dragStart ?? offset
                if dragStart == nil { dragStart = offset }
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) {
                    offset = CGSize(width: start.width + value.translation.width, height: start.height + value.translation.height)
                }
            }
            .onEnded { value in
                dragStart = nil
                guard !reduceMotion else { return }
                // Let go and the wall keeps a little of the throw.
                let throwX = (value.predictedEndTranslation.width - value.translation.width) * 0.5
                let throwY = (value.predictedEndTranslation.height - value.translation.height) * 0.5
                withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.7)) {
                    offset.width += throwX
                    offset.height += throwY
                }
            }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? scale
                if pinchStart == nil { pinchStart = scale }
                scale = min(1.3, max(0.45, start * value.magnification))
            }
            .onEnded { _ in pinchStart = nil }
    }
}

/// A poster on the wall, with its name and shelf under it.
private struct SpacePoster: View {
    let title: SlateTitle
    let size: CGSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PosterTile(title: title, corner: 16)
                .frame(width: size.width, height: size.height)
                .overlay { RoundedRectangle(cornerRadius: 16).stroke(SlatePalette.text.opacity(0.1), lineWidth: 1) }
            Text(title.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(SlatePalette.text.opacity(0.9))
                .lineLimit(1)
                .padding(.top, 6)
            HStack {
                SlateMonoLabel(title.status.label, size: 9)
                Spacer(minLength: 0)
                if let year = title.year { SlateMonoLabel(year, size: 9) }
            }
        }
        .frame(width: size.width)
    }
}
