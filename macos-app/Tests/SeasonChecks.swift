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
