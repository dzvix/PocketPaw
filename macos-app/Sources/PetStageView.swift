import AppKit

private struct Sprite {
    let image: CGImage
    let mask: CGContext
    init(_ url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let cg = CGImageSourceCreateImageAtIndex(source, 0, nil),
            cg.width == 540, cg.height == 640,
            let alpha = CGContext(
                data: nil, width: 540, height: 640, bitsPerComponent: 8, bytesPerRow: 2160,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
        alpha.draw(cg, in: CGRect(x: 0, y: 0, width: 540, height: 640))
        mask = alpha
        image = cg
    }
    func contains(_ p: CGPoint) -> Bool {
        guard p.x >= 0, p.y >= 0, p.x < 540, p.y < 640 else { return false }
        return mask.data!.assumingMemoryBound(to: UInt8.self)[Int(p.y) * mask.bytesPerRow + Int(p.x) * 4 + 3] > 15
    }
}

final class PetStageView: NSView {
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var scene = Scene() { didSet { needsDisplay = true } }
    var onAction: ((Action) -> Void)?
    private var sprites = [Pose: Sprite]()
    private var parts = [WalkPart: Sprite]()
    private var custom: Sprite?
    private let paw: CGImage
    private var sprite: Sprite { custom ?? sprites[scene.pose]! }
    private var down: CGPoint?
    private var previous = CGPoint.zero, anchor = CGPoint.zero
    private var path = 0.0, lastRub = -100.0
    private var sampledAt = 0.0
    private var velocity = CGPoint.zero
    var releaseVelocity: CGPoint {
        ProcessInfo.processInfo.systemUptime - sampledAt < 0.12 ? velocity : .zero
    }
    var draggingPet: Bool { dragging }
    private var head = false, dragging = false, rubbing = false
    private(set) var hovered = false
    private var lastHover = -100.0
    private var button: Int?
    private var walkCursor: CGPoint?
    private var graceEnd = 0.0
    private var bar: CGRect { scene.bar }
    var pressed: Bool { down != nil }
    private let actions: [Action] = [.feed, .ball, .work, .sleep, .dress]

    init(resources: URL) throws {
        guard let source = CGImageSourceCreateWithURL(resources.appendingPathComponent("paw.png") as CFURL, nil),
            let foot = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        paw = foot
        super.init(frame: CGRect(origin: .zero, size: SizeTier.compact.size))
        for part in WalkPart.allCases {
            parts[part] = try Sprite(resources.appendingPathComponent("walk_\(part.rawValue).png"))
        }
        for pose in Pose.allCases where !pose.walking {
            sprites[pose] = try Sprite(resources.appendingPathComponent(pose.rawValue + ".png"))
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    func setPhoto(_ url: URL?) throws { custom = try url.map(Sprite.init) }

    func resetPointerState() {
        down = nil
        dragging = false
        rubbing = false
        button = nil
        hovered = false
        lastHover = -100
        walkCursor = nil
        graceEnd = 0
        scene.capsule = 0
    }

    func clearHoverForWalk(at t: Double, cursor: CGPoint) {
        walkCursor = cursor
        graceEnd = t + 0.5
        hovered = false
        button = nil
        lastHover = -100
    }

    // Ignore menu dismissal and small movements relative to the original
    // screen position. Never disable actual mouse presses or click-through.
    func suppressWalkHover(at t: Double, cursor: CGPoint) -> Bool {
        guard let start = walkCursor else { return false }
        if scene.pose.walking && (t < graceEnd || hypot(cursor.x - start.x, cursor.y - start.y) <= 14) {
            return true
        }
        walkCursor = nil
        return false
    }

    private var rigged: Bool { scene.pose.walking && custom == nil }
    private func body(_ p: CGPoint) -> Bool {
        guard !scene.work || p.y < scene.deskTop else { return false }
        let local = p.applying(scene.photoTransform.inverted())
        guard rigged else { return sprite.contains(local) }
        let gait = scene.gait
        return WalkPart.allCases.reversed().contains { part in
            parts[part]!.contains(local.applying(gait.transform(part).inverted()))
        }
    }
    private func shortcut(_ p: CGPoint) -> Int? {
        guard scene.capsule > 0.03, NSBezierPath(roundedRect: bar, xRadius: 22, yRadius: 22).contains(p) else {
            return nil
        }
        return min(4, Int((p.x - bar.minX) * 5 / bar.width))
    }
    private func active(_ p: CGPoint) -> Bool {
        shortcut(p) != nil || (scene.work && scene.keys.contains(p)) || body(p)
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        active(convert(point, from: superview)) ? self : nil
    }

    // hitTest alone cannot forward clicks to another process. Poll live screen
    // coordinates even while ignored so wake/display transitions cannot stall input.
    func updatePointer(
        _ t: Double,
        screenPoint: CGPoint? = nil,
        pressedButtons: Int = NSEvent.pressedMouseButtons,
        forceSync: Bool = false
    ) -> Double {
        guard let w = window else { return 0 }
        if down != nil && pressedButtons & 1 == 0 {
            down = nil
            dragging = false
            rubbing = false
        }
        let cursor = screenPoint ?? NSEvent.mouseLocation
        let p = convert(w.convertPoint(fromScreen: cursor), from: nil)
        let ignore = !pressed && !active(p)
        if forceSync {
            w.ignoresMouseEvents = !ignore
            w.ignoresMouseEvents = ignore
        } else if w.ignoresMouseEvents != ignore {
            w.ignoresMouseEvents = ignore
        }
        if scene.snowball || scene.snowBurst > 0 {
            hovered = false
            button = nil
            lastHover = -100
            return 0
        }
        button = shortcut(p)
        hovered = !suppressWalkHover(at: t, cursor: cursor) && (body(p) || button != nil)
        if hovered { lastHover = t }
        let target = t - lastHover < 1.4 && !dragging && !scene.airborne ? 1.0 : 0.0
        return max(0, min(1, scene.capsule + (target > 0 ? 0.12 : -0.09)))
    }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = shortcut(p) {
            let action: Action = i == 1 && scene.weather == .snow ? .snowball : actions[i]
            if action == .snowball { resetPointerState() }
            onAction?(action)
            return
        }
        if scene.work && scene.keys.contains(p) {
            onAction?(.tap)
            return
        }
        guard body(p) else { return }
        down = NSEvent.mouseLocation
        previous = NSEvent.mouseLocation
        sampledAt = ProcessInfo.processInfo.systemUptime
        velocity = .zero
        anchor = window!.frame.origin
        head = p.applying(scene.photoTransform.inverted()).y < 365
        path = 0
        dragging = false
        rubbing = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start = down else { return }
        let p = NSEvent.mouseLocation
        let now = ProcessInfo.processInfo.systemUptime
        let dt = max(0.004, now - sampledAt)
        velocity = CGPoint(x: (p.x - previous.x) / dt, y: (p.y - previous.y) / dt)
        sampledAt = now
        path += hypot(p.x - previous.x, p.y - previous.y)
        previous = p
        let dx = p.x - start.x
        let dy = p.y - start.y
        let distance = hypot(dx, dy)
        if distance > (head ? 44 : 9) && distance > path * 0.8 { dragging = true }
        if dragging {
            window?.setFrameOrigin(CGPoint(x: anchor.x + dx, y: anchor.y + dy))
        } else if path > 18 && (head || distance < path * 0.75) {
            rubbing = true
            if event.timestamp - lastRub > 0.18 {
                lastRub = event.timestamp
                onAction?(.rub)
            }
        }
    }
    override func mouseUp(with event: NSEvent) {
        guard down != nil else { return }
        down = nil
        if dragging { onAction?(.moved) } else if !rubbing { onAction?(.click) }
        dragging = false
        rubbing = false
    }
    override func rightMouseDown(with event: NSEvent) { onAction?(.menu) }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.clear(bounds)
        paint(Canvas(c: c))
    }

    func snapshot(wallpaper: CGSize? = nil) throws -> Data {
        let size = wallpaper ?? scene.windowSize
        return try renderBitmap(size) { g in
            let c = g.c
            let stage = CGRect(origin: .zero, size: size)
            g.gradient(stage, scene.night ? 0x201F31 : 0xB1D1E1, scene.night ? 0x644033 : 0xF9DFCA, diagonal: true)
            c.translateBy(x: (size.width - scene.windowSize.width) / 2, y: size.height - scene.windowSize.height)
            c.clip(to: CGRect(origin: .zero, size: scene.windowSize))
            paint(g)
        }
    }

    func seasonSnapshot() throws -> Data {
        let size = CGSize(width: 520, height: 380)
        let s = scene
        return try renderBitmap(size) { g in
            let colors: (Int, Int)
            switch s.weather {
            case .blossom: colors = (0x8BB6BA, 0xFEEDD9)
            case .firefly: colors = (0x15243C, 0x346660)
            case .leaf: colors = (0xAC8A79, 0xFFDB98)
            case .rain: colors = (0x39506C, 0x8FABAF)
            default: colors = (0x516F9A, 0xCDDFED)
            }
            g.gradient(CGRect(origin: .zero, size: size), colors.0, colors.1, diagonal: true)
            for i in 0..<s.weather.count(width: size.width, eco: false) {
                let particle = WeatherParticle(index: i, weather: s.weather)
                let point = particle.sample(s.time, in: size)
                g.layer {
                    g.c.translateBy(x: point.position.x, y: point.position.y)
                    g.c.rotate(by: point.angle)
                    g.c.scaleBy(x: particle.side / 20, y: particle.side / 20)
                    g.c.setAlpha(point.alpha)
                    g.mote(s.weather, variant: particle.variant)
                }
            }
            if s.weather == .snow {
                var track = SnowTrack()
                if s.pose.walking {
                    for x in stride(from: 30, to: 205, by: 22) {
                        track.step(x: CGFloat(x), at: s.time - 1, spacing: 15)
                    }
                }
                g.layer {
                    g.c.translateBy(x: 0, y: size.height - 20)
                    g.bank(width: size.width, depth: 14, track: track, time: s.time)
                }
            }
            g.c.translateBy(x: (size.width - s.windowSize.width) / 2,
                            y: size.height - s.windowSize.height - (s.parachute ? 40 : 0))
            g.c.clip(to: CGRect(origin: .zero, size: s.windowSize))
            paint(g)
        }
    }

    func walkStrip() throws -> Data {
        let original = scene
        defer { scene = original }
        let cell = CGSize(width: 256, height: 160)
        let count = 8
        let size = CGSize(width: cell.width * CGFloat(count), height: cell.height * 2)
        return try renderBitmap(size) { g in
            for (row, background) in [0xF6F1EA, 0x1B1817].enumerated() {
                g.c.setFillColor(color(background).cgColor)
                g.c.fill(CGRect(x: 0, y: CGFloat(row) * cell.height, width: size.width, height: cell.height))
                for column in 0..<count {
                    scene = Scene(tier: .large)
                    scene.pose = .walk
                    scene.walkPhase = Double(column) / Double(count)
                    scene.lift = scene.gait.bob
                    g.layer {
                        g.c.translateBy(x: CGFloat(column) * cell.width + (cell.width - scene.windowSize.width) / 2,
                                        y: CGFloat(row + 1) * cell.height - scene.windowSize.height)
                        paint(g)
                    }
                }
            }
        }
    }

    private func renderBitmap(_ size: CGSize, draw: (Canvas) -> Void) throws -> Data {
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else {
            throw CocoaError(.fileWriteUnknown)
        }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let c = context.cgContext
        c.translateBy(x: 0, y: size.height * 2)
        c.scaleBy(x: 2, y: -2)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        draw(Canvas(c: c))
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }

    private func paint(_ g: Canvas) {
        let s = scene
        let centerX = s.windowSize.width / 2
        g.c.interpolationQuality = .high
        if s.night {
            let glow = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [color(0xFFB652, 0.43).cgColor, color(0xFFB652, 0).cgColor] as CFArray, locations: nil)!
            let center = CGPoint(x: centerX, y: s.windowSize.height - 66)
            g.c.drawRadialGradient(
                glow, startCenter: center, startRadius: 4, endCenter: center, endRadius: 167, options: [])
        }
        if s.parachute { g.canopy(s) }
        if !s.work && !s.airborne {
            for i in 1...9 {
                let k = s.tier.bodyHeight / 280
                g.oval(centerX + s.offset, s.ground - 3, (95 + CGFloat(i) * 3) * k, (3 + CGFloat(i)) * k, ink, 0.018)
            }
        }
        g.layer {
            g.c.concatenate(s.photoTransform)
            let rect = CGRect(x: 0, y: 0, width: 540, height: 640)
            if rigged {
                let gait = s.gait
                for part in WalkPart.allCases {
                    g.layer {
                        g.c.concatenate(gait.transform(part))
                        g.image(parts[part]!.image, in: rect)
                    }
                }
            } else {
                g.image(sprite.image, in: rect)
            }
        }
        g.layer {
            g.c.concatenate(s.transform)
            if s.custom { g.c.translateBy(x: -68, y: 0) }
            g.accessories(s)
            // The tongue hangs in front of the collar in the happy portrait.
            if s.pose == .happy && !s.custom && (s.wear.contains(.scarf) || s.work) {
                g.c.addEllipse(in: CGRect(x: 340, y: 301, width: 49, height: 51))
                g.c.clip()
                g.image(sprite.image, in: CGRect(x: 0, y: 0, width: 540, height: 640))
            }
        }
        if s.work {
            g.layer {
                g.c.translateBy(x: s.deskOffset.x, y: s.deskOffset.y)
                g.desk(s, paw: paw)
            }
            g.layer {
                g.c.setAlpha(s.bubble.isEmpty ? 1 - s.capsule : 0)
                g.box(CGRect(x: 12, y: 18, width: 99, height: 26), 13, ink, 0.8)
                g.label("今日陪敲  \(s.count)", 61, 31, 11, cream, maxWidth: 88)
                if s.chatter > 0 && s.bubble.isEmpty {
                    g.c.setAlpha(min(1, s.chatter * 4) * (1 - s.capsule))
                    g.pill("带薪摸鱼", 49, 80 + s.chatter * 12)
                    g.pill("冲鸭！", s.windowSize.width - 40, 42 + s.chatter * 14)
                }
            }
        }
        g.seasonalDetails(s)
        g.effects(s)
        if !s.bubble.isEmpty {
            g.layer {
                g.c.setAlpha(s.bubbleAlpha)
                let top: CGFloat = s.wear.contains(.hat) ? 30 : (s.pose == .sleep ? 359 : 100)
                let head = CGPoint(x: 338, y: top).applying(s.transform)
                let y = s.work ? (s.capsule > 0 ? 68.0 : 31.0) : max(21, head.y - 26)
                g.pill(s.bubble, centerX, y, maxWidth: s.windowSize.width - 12)
            }
        }
        if s.capsule > 0 {
            g.layer {
                g.c.setAlpha(s.capsule)
                g.layer {
                    g.shadow()
                    g.box(bar, 22, 0xFFFCF6, 0.91)
                }
                let icons = ["🥩", s.weather == .snow ? "❄️" : "🎾", "💻", s.asleep ? "☀️" : "🌙", "🎩"]
                let tips = ["喂冻干", s.weather == .snow ? "扔雪球" : "扔网球", s.work ? "收工" : "陪打工", s.asleep ? "叫醒" : "打盹", "装扮"]
                for i in 0..<5 {
                    let width = bar.width / 5
                    let x = bar.minX + (CGFloat(i) + 0.5) * width
                    if button == i || (i == 2 && s.work) {
                        let highlight = CGRect(x: x - width / 2 + 2, y: bar.minY + 2, width: width - 4, height: 40)
                        g.box(highlight, 20, 0xFFD29A, 0.7)
                    }
                    g.label(icons[i], x, bar.minY + 14, 19)
                    g.label(tips[i], x, bar.minY + 33, 11)
                }
            }
        }
    }
}
