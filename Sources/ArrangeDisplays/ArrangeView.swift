import AppKit

/// A draggable tile representing one display. Geometry is kept in global
/// display "points" space (origin top-left, y down) so it maps 1:1 to what
/// `CGConfigureDisplayOrigin` expects.
private final class Tile {
    let id: CGDirectDisplayID
    var origin: CGPoint          // top-left, points space (y down)
    let size: CGSize             // points
    var isMain: Bool
    let name: String

    init(_ info: DisplayInfo) {
        id = info.id
        origin = info.bounds.origin
        size = info.bounds.size
        isMain = info.isMain
        name = info.name
    }

    var frame: CGRect { CGRect(origin: origin, size: size) }
}

/// Mirrors the native "Arrange Displays" canvas: scaled, draggable display
/// tiles with edge snapping. Calls `onCommit` when a drag ends so the owner can
/// push the new arrangement to the system.
final class ArrangeView: NSView {

    /// Called with the final layout (origins in points) + the main display id.
    var onCommit: (([(id: CGDirectDisplayID, origin: CGPoint)], CGDirectDisplayID) -> Void)?

    private var tiles: [Tile] = []
    private var scale: CGFloat = 1
    private var contentOrigin: CGPoint = .zero   // view-space px of model bounds' top-left

    // Drag state
    private var dragging: Tile?
    private var dragGrabOffset: CGPoint = .zero   // mouse->tile.origin offset, model space
    private var snapGuides: [CGRect] = []         // highlighted neighbor edges (view space), for feedback

    private let tilePadding: CGFloat = 22
    private let snapThresholdPx: CGFloat = 11
    private let cornerRadius: CGFloat = 7

    override var isFlipped: Bool { false }   // standard AppKit (y up); we flip in math

    func setDisplays(_ displays: [DisplayInfo]) {
        tiles = displays.map(Tile.init)
        needsDisplay = true
    }

    // MARK: - Coordinate mapping

    private var modelBounds: CGRect {
        guard let first = tiles.first else { return .zero }
        var r = first.frame
        for t in tiles.dropFirst() { r = r.union(t.frame) }
        return r
    }

    /// Recompute scale + offset to fit the model into the view.
    private func recomputeLayout() {
        let mb = modelBounds
        guard mb.width > 0, mb.height > 0 else { scale = 1; return }
        let availW = bounds.width - tilePadding * 2
        let availH = bounds.height - tilePadding * 2
        scale = min(availW / mb.width, availH / mb.height)
        let contentW = mb.width * scale
        let contentH = mb.height * scale
        contentOrigin = CGPoint(x: (bounds.width - contentW) / 2,
                                y: (bounds.height - contentH) / 2)
    }

    /// Model rect (points, y down) -> view rect (px, y up).
    private func viewRect(for tile: Tile) -> CGRect {
        let mb = modelBounds
        let w = tile.size.width * scale
        let h = tile.size.height * scale
        let left = contentOrigin.x + (tile.origin.x - mb.minX) * scale
        let topFromTop = (tile.origin.y - mb.minY) * scale
        // contentOrigin.y is the gap below the content; content top in view-y:
        let contentTopView = bounds.height - contentOrigin.y
        let bottom = contentTopView - topFromTop - h
        return CGRect(x: left, y: bottom, width: w, height: h)
    }

    private func tile(at point: CGPoint) -> Tile? {
        // Topmost first; main tile drawn last so it wins ties.
        for tile in tiles.reversed() where viewRect(for: tile).contains(point) {
            return tile
        }
        return nil
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        recomputeLayout()
        NSColor.clear.set()
        dirtyRect.fill()

        // Snap guide lines.
        NSColor.controlAccentColor.withAlphaComponent(0.9).setStroke()
        for g in snapGuides {
            let p = NSBezierPath(rect: g)
            p.lineWidth = 2
            p.stroke()
        }

        for tile in tiles {
            let rect = viewRect(for: tile)
            let isDragging = tile === dragging

            let fill = isDragging
                ? NSColor.controlAccentColor.withAlphaComponent(0.18)
                : NSColor(white: 0.16, alpha: 1)
            let stroke = isDragging
                ? NSColor.controlAccentColor
                : NSColor(white: 0.45, alpha: 1)

            let body = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
            fill.setFill()
            body.fill()
            stroke.setStroke()
            body.lineWidth = isDragging ? 2 : 1
            body.stroke()

            // Menu-bar strip on the main display (top edge, since view y is up).
            if tile.isMain, rect.height > 14 {
                let barH: CGFloat = max(5, min(9, rect.height * 0.10))
                let barRect = CGRect(x: rect.minX + 1, y: rect.maxY - barH - 1,
                                     width: rect.width - 2, height: barH)
                let bar = NSBezierPath(roundedRect: barRect, xRadius: 2, yRadius: 2)
                NSColor(white: 0.78, alpha: 1).setFill()
                bar.fill()
            }

            // Label: name + resolution, centered.
            let label = "\(tile.name)\n\(Int(tile.size.width))×\(Int(tile.size.height))"
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            para.lineSpacing = 1
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10, weight: .medium),
                .foregroundColor: NSColor(white: 0.85, alpha: 1),
                .paragraphStyle: para
            ]
            let str = NSAttributedString(string: label, attributes: attrs)
            let textSize = str.size()
            if textSize.width < rect.width - 6 && textSize.height < rect.height - 4 {
                let tr = CGRect(x: rect.minX,
                                y: rect.midY - textSize.height / 2,
                                width: rect.width, height: textSize.height)
                str.draw(in: tr)
            }
        }
    }

    // MARK: - Dragging

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)

        if event.clickCount == 2, let t = tile(at: p) {
            setMain(t)
            return
        }

        guard let t = tile(at: p) else { dragging = nil; return }
        dragging = t
        // Bring to top for drawing/hit order.
        if let idx = tiles.firstIndex(where: { $0 === t }) {
            tiles.remove(at: idx)
            tiles.append(t)
        }
        // Grab offset in model space.
        let modelMouse = modelPoint(fromView: p)
        dragGrabOffset = CGPoint(x: modelMouse.x - t.origin.x, y: modelMouse.y - t.origin.y)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let t = dragging else { return }
        let p = convert(event.locationInWindow, from: nil)
        let modelMouse = modelPoint(fromView: p)
        t.origin = CGPoint(x: modelMouse.x - dragGrabOffset.x,
                           y: modelMouse.y - dragGrabOffset.y)
        applySnapping(to: t)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let t = dragging else { return }
        applySnapping(to: t)
        resolveOverlaps(movedTile: t)
        snapGuides = []
        dragging = nil
        needsDisplay = true
        commit()
    }

    // MARK: - View<->model point conversion

    private func modelPoint(fromView p: CGPoint) -> CGPoint {
        let mb = modelBounds
        let mx = mb.minX + (p.x - contentOrigin.x) / scale
        let contentTopView = bounds.height - contentOrigin.y
        let my = mb.minY + (contentTopView - p.y) / scale
        return CGPoint(x: mx, y: my)
    }

    // MARK: - Snapping

    private func applySnapping(to t: Tile) {
        let threshold = snapThresholdPx / scale
        let others = tiles.filter { $0 !== t }
        guard !others.isEmpty else { snapGuides = []; return }

        var bestDX: (delta: CGFloat, dist: CGFloat)? = nil
        var bestDY: (delta: CGFloat, dist: CGFloat)? = nil

        let tMinX = t.origin.x, tMaxX = t.origin.x + t.size.width, tMidX = t.origin.x + t.size.width / 2
        let tMinY = t.origin.y, tMaxY = t.origin.y + t.size.height, tMidY = t.origin.y + t.size.height / 2

        func consider(_ current: CGFloat, _ target: CGFloat, axis: inout (delta: CGFloat, dist: CGFloat)?) {
            let dist = abs(target - current)
            guard dist <= threshold else { return }
            if axis == nil || dist < axis!.dist { axis = (target - current, dist) }
        }

        for o in others {
            let oMinX = o.origin.x, oMaxX = o.origin.x + o.size.width, oMidX = o.origin.x + o.size.width / 2
            let oMinY = o.origin.y, oMaxY = o.origin.y + o.size.height, oMidY = o.origin.y + o.size.height / 2

            // X: touch (sit beside) + align edges/centers.
            consider(tMinX, oMaxX, axis: &bestDX)   // t to the right of o
            consider(tMaxX, oMinX, axis: &bestDX)   // t to the left of o
            consider(tMinX, oMinX, axis: &bestDX)
            consider(tMaxX, oMaxX, axis: &bestDX)
            consider(tMidX, oMidX, axis: &bestDX)

            // Y: touch (sit above/below) + align edges/centers.
            consider(tMinY, oMaxY, axis: &bestDY)   // t below o
            consider(tMaxY, oMinY, axis: &bestDY)   // t above o
            consider(tMinY, oMinY, axis: &bestDY)
            consider(tMaxY, oMaxY, axis: &bestDY)
            consider(tMidY, oMidY, axis: &bestDY)
        }

        if let dx = bestDX { t.origin.x += dx.delta }
        if let dy = bestDY { t.origin.y += dy.delta }

        // Build guide highlights for any neighbor we now touch.
        snapGuides = []
        for o in others {
            let f = viewRect(for: t)
            let of = viewRect(for: o)
            if abs(f.maxX - of.minX) < 1 || abs(f.minX - of.maxX) < 1 ||
               abs(f.maxY - of.minY) < 1 || abs(f.minY - of.maxY) < 1 {
                snapGuides.append(of.insetBy(dx: -1, dy: -1))
            }
        }
    }

    /// Push the moved tile out of any tile it overlaps, then ensure the whole
    /// set stays connected enough for the window server to accept it.
    private func resolveOverlaps(movedTile t: Tile) {
        var guardCount = 0
        while guardCount < 64, let o = tiles.first(where: { $0 !== t && $0.frame.intersects(t.frame) }) {
            guardCount += 1
            let inter = t.frame.intersection(o.frame)
            // Push along the axis of least penetration.
            if inter.width < inter.height {
                t.origin.x += (t.frame.midX < o.frame.midX) ? -inter.width : inter.width
            } else {
                t.origin.y += (t.frame.midY < o.frame.midY) ? -inter.height : inter.height
            }
        }
    }

    private func setMain(_ t: Tile) {
        guard !t.isMain else { return }
        for tile in tiles { tile.isMain = (tile === t) }
        needsDisplay = true
        commit()
    }

    private func commit() {
        guard let main = tiles.first(where: { $0.isMain }) ?? tiles.first else { return }
        let layout = tiles.map { (id: $0.id, origin: $0.origin) }
        onCommit?(layout, main.id)
    }
}
