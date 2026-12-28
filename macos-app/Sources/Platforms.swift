import AppKit

// AppKit global coordinates throughout. Window Server lists frontmost windows first.
struct DesktopWindow: Equatable {
    let id: CGWindowID
    let rect: CGRect
    // Segments of a partly obscured window share the same physical origin.
    let sourceX: CGFloat

    init(id: CGWindowID, rect: CGRect, sourceX: CGFloat? = nil) {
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

    static func ledges(_ windows: [DesktopWindow], in area: CGRect) -> [DesktopWindow] {
        var result = [DesktopWindow]()
        var blockers = [CGRect]()
        for window in windows where window.rect.intersects(area) {
            let r = window.rect
            defer { blockers.append(r) }
            guard r.maxY > area.minY + 16, r.maxY < area.maxY - 8 else { continue }
            var spans = [r.intersection(area)]
            for other in blockers where other.minY <= r.maxY && other.maxY >= r.maxY {
                spans = spans.flatMap { span -> [CGRect] in
                    if other.maxX <= span.minX || other.minX >= span.maxX { return [span] }
                    var left = span, right = span
                    left.size.width = other.minX - span.minX
                    right.origin.x = other.maxX
                    right.size.width = span.maxX - other.maxX
                    return [left, right].filter { $0.size.width > 36 }
                }
            }
            result += spans.map { DesktopWindow(id: window.id, rect: $0, sourceX: window.sourceX) }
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
    private(set) var parachute = false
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
        guard let r = resting?.rect, let bounds = limits(r, frame: frame, area: area) else { return area }
        return CGRect(x: bounds.lowerBound, y: r.maxY - 10,
                      width: bounds.upperBound - bounds.lowerBound + frame.width, height: frame.height + 10)
    }

    mutating func step(frame: CGRect, area: CGRect, ledges: [DesktopWindow], dt: Double, canJump: Bool = true) -> CGPoint {
        guard area.width > frame.width, area.height > frame.height + 2 else { return frame.origin }
        let floor = area.minY + 2
        let top = area.maxY - frame.height
        let candidates = ledges.filter {
            $0.rect.maxY - 8 <= top && limits($0.rect, frame: frame, area: area) != nil
        }
        func clamp(_ x: CGFloat, _ range: ClosedRange<CGFloat>) -> CGFloat {
            min(range.upperBound, max(range.lowerBound, x))
        }
        if let old = resting {
            if let current = candidates.first(where: {
                let center = frame.midX + $0.sourceX - old.sourceX
                return $0.id == old.id && ($0.rect.minX...$0.rect.maxX).contains(center)
                    && abs($0.rect.maxY - old.rect.maxY) < 180
            }), let range = limits(current.rect, frame: frame, area: area) {
                resting = current
                let x = frame.minX + current.sourceX - old.sourceX
                return CGPoint(x: clamp(x, range), y: current.rect.maxY - 8)
            }
            release(velocity: .zero)
        }
        retry = max(0, retry - dt)
        if canJump && falling == nil && launch == nil && retry == 0, let best = candidates.first {
            target = best.id
            launch = frame.origin
            elapsed = 0
        }
        if let start = launch {
            if let goal = candidates.first(where: { $0.id == target }),
               let range = limits(goal.rect, frame: frame, area: area) {
                elapsed += dt
                let t = min(1, elapsed / 0.62)
                let ease = t * t * (3 - 2 * t)
                let x = start.x + (clamp(start.x, range) - start.x) * ease
                let y = start.y + (goal.rect.maxY - 8 - start.y) * ease + 58 * sin(.pi * t)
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
            let y = $0.rect.maxY - 8
            return lastY >= y && p.y <= y && limits($0.rect, frame: frame, area: area)!.contains(p.x)
        }.max { $0.rect.maxY < $1.rect.maxY }
        if hit != nil || p.y <= floor {
            p.y = hit.map { $0.rect.maxY - 8 } ?? floor
            self = PlatformMotion()
            resting = hit
            retry = 3
        } else {
            falling = p
        }
        return p
    }
}
