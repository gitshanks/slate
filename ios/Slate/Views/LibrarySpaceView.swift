import QuartzCore
import SwiftUI

/// Space (`components/spatial-poster-grid.tsx`): every poster of the shelf on
/// one canvas that repeats in every direction. Drag to wander, pinch to step
/// back; posters swell as they near the middle, like a lens over the wall.
/// Tapping one brings it to the middle and opens its card.
///
/// Drawn to stay smooth under a finger:
/// - One touch handler for the whole wall, so the wall follows a finger from
///   the moment it lands, wherever it lands. A touch counts as a tap only if
///   the wall was at rest when it came down and it barely moved; a touch
///   while the wall is still gliding just catches it.
/// - The glide and the move to a tapped poster run on the display's own clock
///   (`SpaceCamera`), so a finger can stop them anywhere along the way.
/// - The posters sit on one layer that is moved as a whole: a moving wall
///   changes one offset, read by one small view. The set of posters changes
///   only when a whole column or row passes, and the lens is worked out while
///   drawing (`visualEffect`), not by rebuilding views.
struct LibrarySpaceView: View {
    let titles: [SlateTitle]
    /// The title tapped, once it has been brought to its place, and where the
    /// poster then is on screen.
    let onOpen: (SlateTitle, CGRect?) -> Void
    /// Where the open card needs room: the poster is framed to one side of it.
    var framesForCard: CardRoom = .none

    enum CardRoom { case none, right }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var camera = SpaceCamera()
    @State private var scale: CGFloat = 0.7
    @State private var pinchStart: CGFloat?

    private struct OpenContext: Equatable {
        let wall: SpaceWall
        let titles: [SlateTitle]
        let frame: CGRect
    }

    private var columns: Int { min(8, max(4, Int(ceil(sqrt(Double(titles.count) * 1.35))))) }

    var body: some View {
        GeometryReader { proxy in
            let wall = SpaceWall(size: proxy.size, scale: scale, columns: columns, count: titles.count)
            let frame = proxy.frame(in: .global)

            SpaceLayer(camera: camera) {
                SpaceCells(
                    camera: camera,
                    titles: titles,
                    wall: wall,
                    lens: SpaceLens(center: CGPoint(x: frame.midX, y: frame.midY), reach: max(proxy.size.width, proxy.size.height) * 0.62)
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .background {
                RadialGradient(
                    colors: [SlatePalette.accent.opacity(0.07), .clear],
                    center: .center,
                    startRadius: 0,
                    endRadius: max(proxy.size.width, proxy.size.height) * 0.6
                )
            }
            .contentShape(.rect)
            .gesture(touches(wall: wall, frame: frame).simultaneously(with: pinch))
            .onChange(of: wall, initial: true) { _, wall in camera.step = wall.step }
            .onChange(of: OpenContext(wall: wall, titles: titles, frame: frame), initial: true) { _, context in
                // VoiceOver opens a poster through its own action.
                camera.onOpenCell = { open(context.titles[$0.index], at: $0, wall: context.wall, in: context.frame) }
            }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .slatePerfOpen)) { _ in
                let cell = wall.cell(column: camera.origin.column, row: camera.origin.row)
                open(titles[cell.index], at: cell, wall: wall, in: frame)
            }
            #endif
        }
        .onDisappear { camera.stop() }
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
                    camera.move(to: CGSize(width: camera.offset.width - 7, height: camera.offset.height - 4))
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
        }
        #endif
    }

    /// Every touch on the wall. It moves the wall from its first point, with
    /// no wait to see whether it is a tap; when it lifts, it was a tap only if
    /// the wall was at rest when it landed and it stayed within a few points.
    private func touches(wall: SpaceWall, frame: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if camera.touch == nil {
                    camera.touch = SpaceCamera.Touch(start: camera.offset, landedAtRest: !camera.isMoving)
                    camera.stop()
                }
                guard let touch = camera.touch else { return }
                if !touch.moved, hypot(value.translation.width, value.translation.height) > 8 {
                    camera.touch?.moved = true
                }
                camera.move(to: CGSize(
                    width: touch.start.width + value.translation.width,
                    height: touch.start.height + value.translation.height
                ))
            }
            .onEnded { value in
                let touch = camera.touch
                camera.touch = nil
                guard let touch else { return }
                if !touch.moved && !touch.pinched {
                    // Put back the few points a still finger moved the wall.
                    camera.move(to: touch.start)
                    if touch.landedAtRest, let cell = wall.cell(at: value.location, offset: touch.start) {
                        open(titles[cell.index], at: cell, wall: wall, in: frame)
                    }
                } else if !reduceMotion {
                    camera.glide(velocity: value.velocity)
                }
            }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                camera.touch?.pinched = true
                let start = pinchStart ?? scale
                if pinchStart == nil { pinchStart = scale }
                scale = min(1.3, max(0.45, start * value.magnification))
            }
            .onEnded { _ in pinchStart = nil }
    }

    /// Brings a tapped poster to the middle (or to the left of the card on a
    /// wide screen), then opens it.
    private func open(_ title: SlateTitle, at cell: SpaceWall.Cell, wall: SpaceWall, in frame: CGRect) {
        let center = wall.center(of: cell)
        let shift: CGFloat = framesForCard == .right ? 220 : 0
        let target = CGSize(width: -center.x - shift, height: -center.y)
        // Framed in the middle, the poster is at its largest under the lens.
        let size = CGSize(width: SpaceWall.posterSize.width * scale * 1.26, height: SpaceWall.posterSize.height * scale * 1.26)
        let anchor = CGRect(
            x: frame.midX - shift - size.width / 2, y: frame.midY - size.height / 2,
            width: size.width, height: size.height
        )
        if reduceMotion {
            camera.stop()
            camera.move(to: target)
            onOpen(title, anchor)
            return
        }
        camera.spring(to: target)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) { onOpen(title, anchor) }
    }
}

/// Where the wall moves to. It changes `offset` once a frame while the wall
/// moves, and `origin` only when a whole column or row passes the middle, so a
/// moving wall redraws one offset and rebuilds no posters.
@MainActor
@Observable
final class SpaceCamera {
    struct Origin: Equatable {
        var column = 0
        var row = 0
    }

    /// The finger now on the wall.
    struct Touch {
        let start: CGSize
        let landedAtRest: Bool
        var moved = false
        var pinched = false
    }

    private(set) var offset: CGSize = .zero
    private(set) var origin = Origin()

    @ObservationIgnored var step = CGSize(width: 1, height: 1) {
        didSet { updateOrigin() }
    }
    @ObservationIgnored var touch: Touch?
    @ObservationIgnored var onOpenCell: ((SpaceWall.Cell) -> Void)?

    @ObservationIgnored private var velocity: CGSize = .zero
    @ObservationIgnored private var target: CGSize?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastTick: CFTimeInterval?

    var isMoving: Bool { link != nil }

    func move(to newOffset: CGSize) {
        offset = newOffset
        updateOrigin()
    }

    /// Lets go of the wall at a finger's speed; it slows like a scroll view.
    func glide(velocity: CGSize) {
        stop()
        guard hypot(velocity.width, velocity.height) > 40 else { return }
        self.velocity = velocity
        run()
    }

    /// The web's camera spring (mass 0.9, stiffness 105, damping 22).
    func spring(to target: CGSize) {
        stop()
        self.target = target
        run()
    }

    func stop() {
        link?.invalidate()
        link = nil
        lastTick = nil
        velocity = .zero
        target = nil
    }

    private func updateOrigin() {
        let next = Origin(
            column: Int((-offset.width / step.width).rounded(.down)),
            row: Int((-offset.height / step.height).rounded(.down))
        )
        if next != origin { origin = next }
    }

    private func run() {
        let link = CADisplayLink(target: SpaceTicker(camera: self), selector: #selector(SpaceTicker.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    fileprivate func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        let dt = min(1.0 / 30, max(0, now - (lastTick ?? link.timestamp)))
        lastTick = now
        var x = offset
        if let target {
            // Small steps keep the spring steady whatever the frame rate.
            let mass = 0.9, stiffness = 105.0, damping = 22.0
            let steps = max(1, Int((dt * 480).rounded(.up)))
            let h = dt / Double(steps)
            for _ in 0..<steps {
                let ax = (-stiffness * (x.width - target.width) - damping * velocity.width) / mass
                let ay = (-stiffness * (x.height - target.height) - damping * velocity.height) / mass
                velocity.width += ax * h
                velocity.height += ay * h
                x.width += velocity.width * h
                x.height += velocity.height * h
            }
            let settled = hypot(x.width - target.width, x.height - target.height) < 0.3
                && hypot(velocity.width, velocity.height) < 4
            if settled {
                move(to: target)
                stop()
                return
            }
        } else {
            // A scroll view's deceleration, a little quicker.
            let decay = pow(0.996, dt * 1000)
            x.width += velocity.width * dt
            x.height += velocity.height * dt
            velocity.width *= decay
            velocity.height *= decay
            if hypot(velocity.width, velocity.height) < 6 {
                move(to: x)
                stop()
                return
            }
        }
        move(to: x)
    }
}

/// Holds the camera weakly for its display link, which keeps its target.
@MainActor
private final class SpaceTicker: NSObject {
    weak var camera: SpaceCamera?

    init(camera: SpaceCamera) {
        self.camera = camera
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let camera else {
            link.invalidate()
            return
        }
        camera.tick(link)
    }
}

/// The wall's geometry: the web's 142 × 213 poster every 206 pt across and
/// 286 pt down, at the pinch's scale, odd rows set half a step over.
struct SpaceWall: Equatable {
    static let posterSize = CGSize(width: 142, height: 213)
    /// The poster with its name and shelf under it.
    static let cellHeight: CGFloat = 213 + 48

    let size: CGSize
    let scale: CGFloat
    let columns: Int
    let count: Int

    struct Cell {
        let key: String
        let index: Int
        let column: Int
        let row: Int
    }

    var step: CGSize { CGSize(width: 206 * scale, height: 286 * scale) }

    /// A place's centre, from the middle of the wall at rest.
    func center(of cell: Cell) -> CGPoint {
        CGPoint(
            x: CGFloat(cell.column) * step.width + (cell.row.isMultiple(of: 2) ? 0 : step.width / 2),
            y: CGFloat(cell.row) * step.height
        )
    }

    /// Every place on the wall holds a title: the shelf runs on from one place
    /// to the next and starts again at the end, so no gap opens where a short
    /// last row would leave one.
    func cell(column: Int, row: Int) -> Cell {
        let index = count > 0 ? ((row * columns + column) % count + count) % count : 0
        return Cell(key: "\(row):\(column)", index: index, column: column, row: row)
    }

    /// The places on screen around the middle, with one to spare each side.
    func cells(around origin: SpaceCamera.Origin) -> [Cell] {
        guard count > 0 else { return [] }
        let spanX = Int(ceil(size.width / step.width / 2)) + 1
        let spanY = Int(ceil(size.height / step.height / 2)) + 1
        var result: [Cell] = []
        result.reserveCapacity((spanX * 2 + 1) * (spanY * 2 + 1))
        for row in (origin.row - spanY)...(origin.row + spanY) {
            for column in (origin.column - spanX)...(origin.column + spanX) {
                result.append(cell(column: column, row: row))
            }
        }
        return result
    }

    /// The poster under a point of the view, as it is drawn: swollen or shrunk
    /// by the lens.
    func cell(at point: CGPoint, offset: CGSize) -> Cell? {
        guard count > 0 else { return nil }
        let x = point.x - size.width / 2 - offset.width
        let y = point.y - size.height / 2 - offset.height
        let row = Int((y / step.height).rounded())
        let shift = row.isMultiple(of: 2) ? 0 : step.width / 2
        let column = Int(((x - shift) / step.width).rounded())
        let cell = cell(column: column, row: row)
        let center = center(of: cell)
        let onScreen = CGPoint(x: center.x + offset.width, y: center.y + offset.height)
        let reach = max(size.width, size.height) * 0.62
        let focus = max(0, 1 - hypot(onScreen.x, onScreen.y) / reach)
        let grow = scale * (0.5 + 0.76 * focus)
        guard abs(x - center.x) <= Self.posterSize.width * grow / 2,
              abs(y - center.y) <= Self.cellHeight * grow / 2 else { return nil }
        return cell
    }
}

/// How near the middle a poster is, from 0 at the edge of reach to 1.
struct SpaceLens: Sendable, Equatable {
    let center: CGPoint
    let reach: CGFloat

    func focus(of frame: CGRect) -> CGFloat {
        let distance = hypot(frame.midX - center.x, frame.midY - center.y)
        return max(0, 1 - distance / reach)
    }
}

/// The one view that reads the camera's offset each frame.
private struct SpaceLayer<Content: View>: View {
    let camera: SpaceCamera
    @ViewBuilder let content: Content

    var body: some View {
        content.offset(camera.offset)
    }
}

/// The posters around the middle; rebuilt only when the middle passes a
/// column or row.
private struct SpaceCells: View {
    let camera: SpaceCamera
    let titles: [SlateTitle]
    let wall: SpaceWall
    let lens: SpaceLens

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(wall.cells(around: camera.origin), id: \.key) { cell in
                let title = titles[cell.index]
                let center = wall.center(of: cell)
                SpacePoster(title: title, size: SpaceWall.posterSize)
                    .scaleEffect(wall.scale)
                    .visualEffect { content, geometry in
                        let focus = lens.focus(of: geometry.frame(in: .global))
                        return content
                            .scaleEffect(0.5 + 0.76 * focus)
                            .opacity(0.55 + 0.45 * min(1, focus * 1.6))
                    }
                    .position(x: wall.size.width / 2 + center.x, y: wall.size.height / 2 + center.y)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { camera.onOpenCell?(cell) }
            }
        }
        .frame(width: wall.size.width, height: wall.size.height)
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
