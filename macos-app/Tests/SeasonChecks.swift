import AppKit

extension Behavior {
    static func checkSeasons() throws {
        var state = PetState()
        state.taps = 723
        state.custom = true
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
        for key in ["weather", "windowWalk", "savePower", "avoidFullscreen"] { json.removeValue(forKey: key) }
        let old = try JSONDecoder().decode(PetState.self, from: JSONSerialization.data(withJSONObject: json))
        precondition(old.taps == 723 && old.custom && old.climate == .off && !old.onWindows && !old.eco)
        state.weather = .automatic
        state.savePower = true
        let saved = try JSONDecoder().decode(PetState.self, from: JSONEncoder().encode(state))
        precondition(saved.eco && saved.climate == .automatic)
        let months = (1...12).map { Weather.automatic.resolved(month: $0) }
        precondition(months == [.snow,.snow,.blossom,.blossom,.blossom,.firefly,.firefly,.firefly,.leaf,.leaf,.leaf,.snow])
        precondition(Weather.rain.resolved(month: 2) == .rain)
        for weather in Weather.allCases where weather != .off && weather != .automatic {
            precondition(weather.count(width: 1440, eco: true) < weather.count(width: 1440, eco: false))
        }
        var m = Motion()
        state.weather = .snow
        m.ball = 10
        m.snowball = true
        let chase = m.frame(10.7, state, dark: false)
        precondition(chase.snowball && chase.custom && chase.pose.walking)
        for tier in SizeTier.allCases {
            state.size = tier
            let scene = m.frame(10.84, state, dark: false)
            precondition(!scene.mirrored && scene.snowballCenter.x > scene.windowSize.width / 2 + scene.offset)
            precondition(scene.snowballCenter.x + 16 <= scene.windowSize.width)
        }
        let caught = m.frame(11.5, state, dark: false)
        precondition(caught.pose == .eat && caught.snowball)
        precondition(m.frame(12, state, dark: false).snowBurst > 0)
        precondition(m.frame(14, state, dark: false).snowBurst == 0)
        let sky = WeatherPanel(frame: CGRect(x: 0, y: 0, width: 800, height: 600),
                               weather: .snow, eco: true, at: 0)
        precondition(sky.ignoresMouseEvents && !sky.canBecomeKey && !sky.canBecomeMain)
        sky.update(20, area: sky.frame, ledges: [], walker: nil, spacing: 16)
        precondition(sky.contentView?.layer?.sublayers?.count == Weather.snow.count(width: 800, eco: true) + 1)
        try checkPlatforms()
        try checkWindowWalk()
        try checkWindowPoses()
        try checkAvoidance()
    }

    static func checkAvoidance() throws {
        var state = PetState()
        state.muted = true
        state.battery = false
        state.avoidFullscreen = true
        let app = try AppDelegate(stage: PetStageView(resources: resources), state: state, persist: { _ in })
        defer {
            app.panel.orderOut(nil)
            app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
            NSStatusBar.system.removeStatusItem(app.status)
        }
        let screen = try unwrapScreen(app.panel)
        var scans = 0
        app.environment.scanWindows = {
            scans += 1
            return [.init(id: 42, rect: screen.frame)]
        }
        app.panel.orderFrontRegardless()
        app.reminders.focusEnd = .distantPast
        app.tick()
        precondition(app.panel.alphaValue == 0 && app.panel.ignoresMouseEvents)
        precondition(app.notices.count == 1 && app.notices[0].1)
        app.state.avoidFullscreen = false
        app.tick()
        precondition(app.panel.alphaValue == 1 && !app.motion.bubble.isEmpty && app.notices.isEmpty)
        precondition(scans == 1 && app.environment.platforms.isEmpty)
    }

    private static func unwrapScreen(_ panel: PetPanel) throws -> NSScreen {
        guard let screen = panel.screen ?? NSScreen.main else { throw CheckFailure("需要图形会话") }
        return screen
    }

    static func checkWindowWalk() throws {
        let area = CGRect(x: -1200, y: 50, width: 1200, height: 800)
        let large = DesktopWindow(id: 9, rect: CGRect(x: -1140, y: 100, width: 1100, height: 738))
        let lower = DesktopWindow(id: 8, rect: CGRect(x: -830, y: 260, width: 750, height: 570))
        let low = DesktopWindow(id: 7, rect: CGRect(x: -1150, y: 80, width: 670, height: 230))
        for tier in SizeTier.allCases {
            var frame = CGRect(origin: CGPoint(x: -900, y: 52), size: tier.size)
            var physics = PlatformMotion()
            func run(_ windows: [DesktopWindow], steps: Int = 90, canJump: Bool = true) {
                let edges = DesktopWindow.ledges(windows, in: area, petHeight: tier.bodyHeight)
                for _ in 0..<steps {
                    frame.origin = physics.step(frame: frame, area: area, ledges: edges,
                                                dt: 1.0 / 60, canJump: canJump, bodyHeight: tier.bodyHeight)
                    precondition(area.contains(frame), "Transparent panel must remain on this display")
                }
            }
            run([large])
            precondition(physics.support == large.id && physics.lounging)
            precondition(frame.minY > large.rect.minY && frame.minY < large.rect.minY + 30)
            precondition(DesktopWindow.ledges([large], in: area).first?.rect.maxY == large.rect.maxY)
            let moved = DesktopWindow(id: large.id, rect: large.rect.offsetBy(dx: 22, dy: -12))
            let origin = frame.origin
            run([moved], steps: 1)
            precondition(frame.minX == origin.x + 22 && frame.minY == origin.y - 12)
            run([lower, moved], canJump: false)
            precondition(physics.support == large.id)
            run([lower, moved])
            precondition(physics.support == lower.id && !physics.lounging && frame.minY >= lower.rect.minY)
            run([low, lower])
            precondition(physics.support == low.id && frame.minY + 8 == low.rect.maxY)
            let top = area.maxY - tier.bodyHeight - 12
            let high = DesktopWindow(id: 5, rect: CGRect(x: -1170, y: 110, width: 1080, height: top - 110))
            run([high, low])
            precondition(physics.support == high.id && physics.rise > 0)
            var scene = Scene(tier: tier)
            scene.perchRise = physics.rise
            precondition(abs(frame.maxY - scene.ground - top) < 0.01 && scene.ground >= tier.bodyHeight)
            scene.capsule = 1
            precondition(scene.ground < scene.bar.minY && scene.bar.maxY <= frame.height)
            precondition(physics.walkingArea(frame: frame, area: area).minY + 2 == frame.minY)
            run([], steps: 360)
            precondition(physics.support == nil && physics.rise == 0 && frame.minY == area.minY + 2)
        }
    }

    static func checkWindowPoses() throws {
        var state = PetState()
        state.allowDesktopWalk = true
        state.windowWalk = true
        let view = try PetStageView(resources: resources)
        let app = AppDelegate(stage: view, state: state, persist: { _ in })
        defer { NSStatusBar.system.removeStatusItem(app.status) }
        let parent = NSView(frame: view.bounds)
        parent.addSubview(view)
        let area = try unwrapScreen(app.panel).visibleFrame
        var frame = app.panel.frame
        func settle(_ rect: CGRect, at t: Double) {
            app.environment.scanWindows = { [.init(id: 55, rect: rect)] }
            app.environment.update(t, pet: app.panel, state: state, walking: false)
            for _ in 0..<60 {
                frame.origin = app.physics.step(frame: frame, area: area, ledges: app.environment.platforms,
                                                dt: 1.0 / 60, bodyHeight: state.size.bodyHeight)
            }
            app.motion.lastTouch = t - 5
            app.refreshScene(at: t)
        }
        settle(area.insetBy(dx: 10, dy: 10), at: 10)
        precondition(view.scene.pose == .sleep && !view.scene.asleep && !app.motion.nap)
        app.refreshScene(at: 10.1, capsule: 1)
        precondition(view.scene.pose == .idle && view.scene.capsule == 1)
        app.motion.nap = true
        app.refreshScene(at: 10.2, capsule: 0)
        precondition(view.scene.asleep)
        app.motion.nap = false
        settle(area.insetBy(dx: 10, dy: 150), at: 20)
        app.refreshScene(at: 20.1, capsule: 1)
        let scene = view.scene
        precondition(scene.perchRise > 0)
        for point in [CGPoint(x: 364, y: 299).applying(scene.photoTransform),
                      CGPoint(x: scene.bar.midX, y: scene.bar.midY)] {
            precondition(view.hitTest(view.convert(point, to: parent)) === view)
        }
        precondition(view.hitTest(view.convert(CGPoint(x: 3, y: 3), to: parent)) == nil)
    }

    static func checkPlatforms() throws {
        let area = CGRect(x: -1200, y: -100, width: 1200, height: 900)
        let panel = CGRect(x: -950, y: -98, width: 268, height: 282)
        let back = DesktopWindow(id: 3, rect: CGRect(x: -1100, y: -20, width: 1000, height: 380))
        let front = DesktopWindow(id: 2, rect: CGRect(x: -600, y: 100, width: 480, height: 400))
        let rails = DesktopWindow.ledges([front, back], in: area)
        precondition(rails.first?.id == 2 && rails.last?.id == 3 && rails.last!.rect.maxX <= -600)
        precondition(DesktopWindow.cocoaRect(CGRect(x: -1100, y: 540, width: 1000, height: 380),
                                             primaryTop: 900) == back.rect)
        precondition(DesktopWindow.covers(area, windows: [.init(id: 9, rect: area)]))
        precondition(!DesktopWindow.covers(area, windows: [back, front]))
        var physics = PlatformMotion()
        let asleep = physics.step(frame: panel, area: area, ledges: [back], dt: 0.05, canJump: false)
        precondition(asleep == panel.origin && !physics.airborne)
        var frame = panel
        func step(_ ledges: [DesktopWindow]) {
            frame.origin = physics.step(frame: frame, area: area, ledges: ledges, dt: 1.0 / 60)
            precondition(area.contains(frame))
        }
        for _ in 0..<60 { step([back]) }
        precondition(physics.support == 3 && frame.minY == back.rect.maxY - 8)
        let blocker = DesktopWindow(id: 6, rect: CGRect(x: -700, y: 250, width: 200, height: 320))
        let pieces = DesktopWindow.ledges([blocker, back], in: area)
        let original = frame
        frame.origin.x = -410
        step(pieces)
        guard frame.minX == -410 else { throw CheckFailure("Partial occlusion moved a supported pet") }
        step([back])
        precondition(frame.minX == -410)
        frame = original
        let moved = DesktopWindow(id: 3, rect: back.rect.offsetBy(dx: 30, dy: -10))
        let oldX = frame.minX
        step([moved])
        precondition(frame.minX == oldX + 30 && frame.minY == moved.rect.maxY - 8)
        var opened = false
        for _ in 0..<200 {
            step([])
            opened = opened || physics.parachute
        }
        precondition(opened && frame.minY == panel.minY && !physics.parachute)
        frame.origin.y = 480
        physics.release(velocity: CGPoint(x: 900, y: 0))
        for _ in 0..<140 { step([back]) }
        precondition(physics.support == 3 && frame.minX > oldX)
        var snow = SnowTrack()
        for i in 0...200 { snow.step(x: CGFloat(i * 16), at: Double(i) / 10, spacing: 14) }
        precondition(snow.prints.count <= 48 && snow.prints.count > 1)
        snow.expire(at: 100)
        precondition(snow.prints.isEmpty)
    }
}
