import AppKit
import QuartzCore

private final class SkyView: NSView {
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
}

// Rasterize small reusable textures only. No per-frame desktop-sized bitmap.
private func texture(_ size: CGSize, draw: (Canvas) -> Void) -> CGImage? {
    guard let c = CGContext(data: nil, width: Int(ceil(size.width * 2)), height: Int(ceil(size.height * 2)),
                            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    c.translateBy(x: 0, y: size.height * 2)
    c.scaleBy(x: 2, y: -2)
    draw(Canvas(c: c))
    return c.makeImage()
}

final class WeatherPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    private let sky: SkyView
    private var motes = [(WeatherParticle, CALayer)]()
    private var banks = [CALayer]()
    private var tracks = [CGWindowID: SnowTrack]()
    private var lastBank = -Double.infinity
    private var lastRender = -Double.infinity
    private var lastEdges = [DesktopWindow]()
    private var lastDepth = 0.0
    let weather: Weather
    let eco: Bool
    let start: Double

    init(frame: CGRect, weather: Weather, eco: Bool, at t: Double) {
        self.weather = weather
        self.eco = eco
        start = t
        sky = SkyView(frame: CGRect(origin: .zero, size: frame.size))
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        level = .floating
        contentView = sky
        sky.wantsLayer = true
        let textures = (0..<3).map { variant in
            texture(CGSize(width: 20, height: 20)) { g in
                g.c.translateBy(x: 10, y: 10)
                g.mote(weather, variant: variant)
            }
        }
        for i in 0..<weather.count(width: frame.width, eco: eco) {
            let particle = WeatherParticle(index: i, weather: weather)
            let layer = CALayer()
            layer.bounds.size = CGSize(width: particle.side, height: particle.side)
            layer.contents = textures[particle.variant]
            sky.layer?.addSublayer(layer)
            motes.append((particle, layer))
        }
    }

    func update(_ t: Double, area: CGRect, ledges: [DesktopWindow], walker: CGRect?, spacing: CGFloat) {
        guard t - lastRender >= (eco ? 1.0 / 12 : 1.0 / 30) - 0.001 else { return }
        lastRender = t
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for (particle, layer) in motes {
            let sample = particle.sample(t - start, in: sky.bounds.size)
            layer.position = sample.position
            layer.setAffineTransform(CGAffineTransform(rotationAngle: sample.angle))
            layer.opacity = Float(sample.alpha)
        }
        guard weather == .snow else { return }
        let edges = [DesktopWindow(id: 0, rect: CGRect(x: area.minX, y: area.minY,
                                                       width: area.width, height: 0))] + ledges
        let depth = min(14, 3 + floor((t - start) * 0.75))
        if let pet = walker, let edge = edges.first(where: {
            abs($0.rect.maxY - pet.minY - 8) <= 11 && ($0.rect.minX...$0.rect.maxX).contains(pet.midX)
        }) {
            tracks[edge.id, default: SnowTrack()].step(x: pet.midX - edge.sourceX, at: t, spacing: spacing)
        }
        let changed = lastEdges != edges || depth != lastDepth
        guard changed || (!tracks.isEmpty && t - lastBank >= 0.2) else { return }
        lastBank = t
        lastDepth = depth
        lastEdges = edges
        for id in Array(tracks.keys) {
            tracks[id]?.expire(at: t)
            if tracks[id]?.prints.isEmpty == true { tracks.removeValue(forKey: id) }
        }
        while banks.count > edges.count { banks.removeLast().removeFromSuperlayer() }
        for (i, edge) in edges.enumerated() {
            if i == banks.count {
                let bank = CALayer()
                sky.layer?.addSublayer(bank)
                banks.append(bank)
            }
            let r = edge.rect
            banks[i].frame = CGRect(x: r.minX - frame.minX, y: frame.maxY - r.maxY - 20, width: r.width, height: 20)
            banks[i].contents = texture(banks[i].bounds.size) { g in
                g.bank(width: r.width, depth: depth, track: tracks[edge.id] ?? SnowTrack(),
                       time: t, offset: edge.sourceX - r.minX)
            }
        }
    }
}

final class DesktopEnvironment {
    private struct Surface {
        let sky: WeatherPanel
        let area: CGRect
        let ledges: [DesktopWindow]
    }
    private var skies = [Int: Surface]()
    private var petScreen: CGRect?
    private var lastSettings: [Bool] = []
    var scanWindows: () -> [DesktopWindow] = DesktopWindow.visible
    private var lastScan = -Double.infinity
    private var lastChoice = Weather.off
    private var nextSeasonCheck = 0.0
    private(set) var weather = Weather.off
    private(set) var suppressed = false
    private(set) var platforms = [DesktopWindow]()

    func hide() {
        for surface in skies.values { surface.sky.orderOut(nil) }
        skies.removeAll()
        petScreen = nil
        platforms.removeAll()
        suppressed = false
        lastScan = -.infinity
        nextSeasonCheck = 0
    }

    func update(_ t: Double, pet: PetPanel, state: PetState, walking: Bool, perchRise: CGFloat = 0) {
        let avoid = state.avoidFullscreen == true
        if lastChoice != state.climate || t >= nextSeasonCheck {
            weather = state.climate.current
            lastChoice = state.climate
            nextSeasonCheck = t + 60
            lastScan = -.infinity
        }
        if weather == .off && !state.onWindows && !avoid {
            if petScreen != nil || !skies.isEmpty { hide() }
            return
        }
        let scanInterval = state.onWindows ? (state.eco ? 0.2 : 0.08) : (state.eco ? 0.75 : 0.35)
        let current = (pet.screen ?? NSScreen.main)?.frame
        let settings = [state.onWindows, avoid, state.eco]
        if t - lastScan >= scanInterval || petScreen != current || lastSettings != settings {
            lastScan = t
            petScreen = current
            lastSettings = settings
            let windows = state.onWindows || weather == .snow || avoid ? scanWindows() : []
            suppressed = false
            platforms = []
            var next = [Int: Surface]()
            for (key, screen) in NSScreen.screens.enumerated() {
                let onPetScreen = current == screen.frame
                if avoid && DesktopWindow.covers(screen.frame, windows: windows) {
                    if onPetScreen { suppressed = true }
                    continue
                }
                let area = screen.visibleFrame
                if onPetScreen && state.onWindows {
                    platforms = DesktopWindow.ledges(windows, in: area, petHeight: state.size.bodyHeight)
                }
                guard weather != .off else { continue }
                let edges = weather == .snow ? DesktopWindow.ledges(windows, in: area) : []
                let sky: WeatherPanel
                if let existing = skies[key]?.sky, existing.frame == screen.frame,
                   existing.weather == weather, existing.eco == state.eco {
                    sky = existing
                } else {
                    sky = WeatherPanel(frame: screen.frame, weather: weather, eco: state.eco, at: t)
                    sky.orderFrontRegardless()
                    if onPetScreen && state.alwaysOnTop { pet.orderFrontRegardless() }
                }
                next[key] = Surface(sky: sky, area: area, ledges: edges)
            }
            for (key, surface) in skies where next[key]?.sky !== surface.sky { surface.sky.orderOut(nil) }
            skies = next
        }
        for surface in skies.values {
            let walker = walking && current == surface.sky.frame
                ? pet.frame.offsetBy(dx: 0, dy: perchRise) : nil
            surface.sky.update(t, area: surface.area, ledges: surface.ledges,
                               walker: walker, spacing: max(12, Gait.stride * state.size.photoScale / 2))
        }
    }
}
