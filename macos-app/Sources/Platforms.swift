import AppKit

// AppKit global coordinates throughout. Window Server lists frontmost windows first.
struct DesktopWindow: Equatable {
    enum Edge { case top, bottom, lounge }
    let edge: Edge
    var footY: CGFloat {
        switch edge {
        case .top: return rect.maxY
        case .bottom: return rect.minY + 10
        case .lounge: return rect.minY + 20
        }
    }
    let id: CGWindowID
    let rect: CGRect
    // Segments of a partly obscured window share the same physical origin.
    let sourceX: CGFloat

    init(id: CGWindowID, rect: CGRect, sourceX: CGFloat? = nil, edge: Edge = .top) {
        self.edge = edge
        self.id = id
        self.rect = rect
        self.sourceX = sourceX ?? rect.minX
    }

    static func cocoaRect(_ rect: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }

    static func visible() -> [DesktopWindow] {
        guard let top = NSScreen.screens.first?.frame.maxY,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [] }
        let own = ProcessInfo.processInfo.processIdentifier
        return rows.compactMap { row in
            guard row[kCGWindowLayer as String] as? Int == 0,
                  row[kCGWindowOwnerPID as String] as? Int32 != own,
                  let id = row[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = row[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  rect.width >= 50, rect.height >= 32,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0.1 else { return nil }
            return DesktopWindow(id: id, rect: cocoaRect(rect, primaryTop: top))
        }
    }

    static func covers(_ screen: CGRect, windows: [DesktopWindow]) -> Bool {
        windows.contains { $0.rect.contains(screen.insetBy(dx: 2, dy: 2)) }
    }

    // Snow always belongs to the real top edge. Pets can also use the
    // inside of a tall window without creating a snowbank over its controls.
    static func ledges(_ windows: [DesktopWindow], in area: CGRect,
                       petHeight: CGFloat? = nil) -> [DesktopWindow] {
        var result = [DesktopWindow]()
        var blockers = [CGRect]()
        for window in windows where window.rect.intersects(area) {
            let r = window.rect
            defer { blockers.append(r) }
            guard r.maxY > area.minY + 16 else { continue }
            let visible = r.intersection(area)
            let edge: Edge
            if let height = petHeight, area.maxY - r.maxY < height + 8 {
                guard visible.height >= height + 28 else { continue }
                edge = visible.height >= area.height * 0.85 && visible.width >= area.width * 0.8
                    ? .lounge : .bottom
            } else {
                guard r.maxY < area.maxY - 8 else { continue }
                edge = .top
            }
            let y = DesktopWindow(id: window.id, rect: visible, edge: edge).footY
            var spans = [visible]
            for other in blockers where other.minY <= y && other.maxY >= y {
                spans = spans.flatMap { span -> [CGRect] in
                    if other.maxX <= span.minX || other.minX >= span.maxX { return [span] }
                    var left = span, right = span
                    left.size.width = other.minX - span.minX
                    right.origin.x = other.maxX
                    right.size.width = span.maxX - other.maxX
                    return [left, right].filter { $0.size.width > 36 }
                }
            }
            result += spans.map { DesktopWindow(id: window.id, rect: $0, sourceX: window.sourceX, edge: edge) }
        }
        return result
    }
}

// The origin of the pet panel is 8 pt below its soles. Keep subpixel motion
// between refreshes even when WindowServer rounds the panel's coordinates.
struct PlatformMotion {
    private var resting: DesktopWindow?
    private var launch: CGPoint?
    private var target: CGWindowID?
    private var elapsed = 0.0
    private var falling: CGPoint?
    private var velocity = CGPoint.zero
    private var drop = 0.0
    private var retry = 0.0
    // Only the visible pet needs to fit above the ledge. Keep the transparent
    // part of its panel inside the display and lift the local drawing instead.
    private(set) var rise: CGFloat = 0
    private(set) var parachute = false
    var compression: CGFloat {
        launch != nil && elapsed < 0.12 ? 0.10 * sin(.pi * elapsed / 0.12) : 0
    }
    var lounging: Bool { resting?.edge == .lounge }
    var airborne: Bool { falling != nil || launch != nil }
    var support: CGWindowID? { resting?.id }
    var lean: CGFloat { min(0.09, max(-0.09, velocity.x / 4000)) }

    mutating func release(velocity v: CGPoint) {
        self = PlatformMotion()
        velocity = CGPoint(x: min(650, max(-650, v.x * 0.45)), y: min(360, max(-480, v.y * 0.28)))
        falling = .zero
        drop = -1
    }

    private func limits(_ r: CGRect, frame: CGRect, area: CGRect) -> ClosedRange<CGFloat>? {
        let pad = frame.width * 0.30
        let lo = max(area.minX, r.minX + pad - frame.width / 2)
        let hi = min(area.maxX - frame.width, r.maxX - pad - frame.width / 2)
        return hi - lo >= 24 ? lo...hi : nil
    }

    func walkingArea(frame: CGRect, area: CGRect) -> CGRect {
        guard let resting, let bounds = limits(resting.rect, frame: frame, area: area) else { return area }
        return CGRect(x: bounds.lowerBound, y: resting.footY - 10 - rise,
                      width: bounds.upperBound - bounds.lowerBound + frame.width, height: frame.height + 10)
    }

    mutating func step(frame: CGRect, area: CGRect, ledges: [DesktopWindow], dt: Double,
                       canJump: Bool = true, bodyHeight: CGFloat? = nil) -> CGPoint {
        guard area.width > frame.width, area.height > frame.height + 2 else { return frame.origin }
        let top = area.maxY - min(frame.height, (bodyHeight ?? frame.height) + 16)
        var point = advance(frame: frame.offsetBy(dx: 0, dy: rise), area: area, ledges: ledges,
                            dt: dt, canJump: canJump, top: top)
        rise = max(0, point.y + frame.height - area.maxY)
        point.y -= rise
        return point
    }

    private mutating func advance(frame: CGRect, area: CGRect, ledges: [DesktopWindow],
                                  dt: Double, canJump: Bool, top: CGFloat) -> CGPoint {
        let floor = area.minY + 2
        let candidates = ledges.filter {
            $0.footY - 8 <= top && limits($0.rect, frame: frame, area: area) != nil
        }
        func clamp(_ x: CGFloat, _ range: ClosedRange<CGFloat>) -> CGFloat {
            min(range.upperBound, max(range.lowerBound, x))
        }
        retry = max(0, retry - dt)
        if let old = resting {
            let current = candidates.first {
                let center = frame.midX + $0.sourceX - old.sourceX
                return $0.id == old.id && ($0.rect.minX...$0.rect.maxX).contains(center)
            }
            // Keep the current segment when an occluder splits the same window.
            // A newly frontmost window may take over once the pet is free.
            let change = canJump && retry == 0 && candidates.first?.id != old.id
            if !change, let current, (current.edge == .top) == (old.edge == .top),
               let range = limits(current.rect, frame: frame, area: area) {
                resting = current
                let x = frame.minX + current.sourceX - old.sourceX
                return CGPoint(x: clamp(x, range), y: current.footY - 8)
            }
            if canJump, retry == 0, let best = candidates.first, current != nil || best.footY > old.footY {
                resting = nil
            } else {
                release(velocity: .zero)
            }
        }
        if canJump && falling == nil && launch == nil && retry == 0, let best = candidates.first {
            target = best.id
            launch = frame.origin
            elapsed = 0
        }
        if let start = launch {
            if let goal = candidates.first(where: { $0.id == target }),
               let range = limits(goal.rect, frame: frame, area: area) {
                elapsed += dt
                let t = min(1, max(0, (elapsed - 0.12) / 0.68))
                let middle = (range.lowerBound + range.upperBound) / 2
                let direction: CGFloat = start.x < middle ? 1 : -1
                let landing = clamp(start.x + direction * 108, range)
                let x = start.x + (landing - start.x) * t
                let dy = goal.footY - 8 - start.y
                let arc = max(58, abs(dy) * 0.45 + 25)
                let y = start.y + dy * t + 4 * arc * t * (1 - t)
                if t == 1 {
                    resting = goal
                    launch = nil
                }
                return CGPoint(x: x, y: min(top, y))
            }
            release(velocity: .zero)
        }
        guard var p = falling else {
            if frame.minY <= floor + 0.5 { return CGPoint(x: frame.minX, y: floor) }
            release(velocity: .zero)
            return frame.origin
        }
        if drop < 0 { p = frame.origin; drop = 0 }
        let lastY = p.y
        velocity.y -= 1480 * dt
        velocity.x *= exp(-2.5 * dt)
        if drop > 110 { parachute = true }
        if parachute { velocity.y = max(-155, velocity.y) }
        p.x = clamp(p.x + velocity.x * dt, area.minX...(area.maxX - frame.width))
        p.y = min(top, p.y + velocity.y * dt)
        drop += max(0, lastY - p.y)
        let hit = candidates.filter {
            let y = $0.footY - 8
            return lastY >= y && p.y <= y && limits($0.rect, frame: frame, area: area)!.contains(p.x)
        }.max { $0.footY < $1.footY }
        if hit != nil || p.y <= floor {
            p.y = hit.map { $0.footY - 8 } ?? floor
            self = PlatformMotion()
            resting = hit
            retry = 3
        } else {
            falling = p
        }
        return p
    }
}
