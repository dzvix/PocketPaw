import AppKit
import AVFoundation

struct CheckFailure: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

@main
struct Behavior {
    static let resources = URL(fileURLWithPath: CommandLine.arguments[2])

    static func main() throws {
        _ = NSApplication.shared
        var state = PetState()
        precondition(!state.allowDesktopWalk && state.drinkMinutes == 45 && state.homeMinutes == 1080)
        state.toggle(.hat)
        state.toggle(.glasses)
        state.toggle(.shades)
        precondition(state.accessories == [.hat, .shades])
        state.taps = 500
        state.resetDay(state.day.addingTimeInterval(90000))
        precondition(state.taps == 0)

        var motion = Motion()
        for i in 0..<4 { precondition(!motion.click(Double(i) / 2)) }
        precondition(motion.click(2.5))
        precondition(motion.frame(2.6, state, dark: false).pose == .happy)
        motion.nap = true
        let sleep = motion.frame(2.7, state, dark: false)
        precondition(sleep.pose == .sleep && sleep.night)
        var walk = Walk(direction: -1, remaining: 200)
        var stride = Motion()
        stride.walk = walk
        let first = stride.frame(1, state, dark: false).pose
        precondition(first.walking)
        for i in 1...60 {
            _ = stride.walk!.advance(x: 80, bounds: 0...100, dt: 1 / 60)
            precondition(stride.frame(1 + Double(i) / 60, state, dark: false).pose == first,
                         "Walking must retain one body throughout the cycle")
        }
        precondition(walk.advance(x: 80, bounds: 0...100, dt: 1) == 36, "44 pt/s")
        precondition(walk.advance(x: 2, bounds: 0...100, dt: 0.5) == 0 && walk.direction == 1)

        precondition(walk.travelled == 46 && walk.remaining == 154, "Count only distance up to edge")
        precondition(walk.advance(x: 0, bounds: 0...100, dt: 0.5) == 22)
        var short = Walk(direction: 1, remaining: 0.3)
        _ = short.advance(x: 90, bounds: 0...100, dt: 1)
        precondition(short.remaining == 0, "Finish fractional steps without floating-point residue")
        let tiers = SizeTier.allCases
        let sizes = [CGSize(width: 236, height: 236), CGSize(width: 268, height: 282),
                     CGSize(width: 306, height: 336), CGSize(width: 366, height: 410)]
        precondition(tiers.map(\.rawValue) == ["迷你", "小巧", "标准", "大只"], "V2 size tiers")
        precondition(tiers.map(\.size) == sizes && state.size == tiers[1])
        for (key, index) in [("mini", 0), ("regular", 2), ("large", 3)] {
            var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
            old["taps"] = 724
            for value in [key, tiers[index].rawValue] {
                old["size"] = value
                let data = try JSONSerialization.data(withJSONObject: old)
                let restored = try JSONDecoder().decode(PetState.self, from: data)
                precondition(restored.size == tiers[index] && restored.taps == 724)
            }
        }
        for tier in tiers {
            state.size = tier
            state.working = true
            let expanded = tier == .mini || tier == .compact
            precondition(state.windowSize == (expanded ? CGSize(width: 296, height: 332) : tier.size))
            state.working = false
            precondition(state.windowSize == tier.size)
        }
        try checkSeasons()
        try checkWalking(state)
        try checkSound()
        try checkImmediateActions()
        checkMonitorLifecycle()
        if let fixture = ProcessInfo.processInfo.environment["ASTRONAUT_FIXTURE"] {
            try checkVisionFixture(fixture)
        }
        try checkTimerAfterWake()
        try checkWakeAndPointerRecovery()

        var reminders = Reminders()
        let low = PowerReading(plugged: false, percent: 20)
        precondition(reminders.checkPower(low) != nil)
        precondition(reminders.checkPower(low) == nil)
        precondition(reminders.checkPower(.init(plugged: true, percent: 20)) != nil)
        precondition(reminders.checkPower(low) != nil)
        state.battery = false
        let now = Calendar.current.startOfDay(for: Date())
        reminders.focusEnd = now.addingTimeInterval(60)
        precondition(reminders.remaining(now) == "01:00")
        reminders.scheduleDrink(30, now: now)
        reminders.scheduleHome(1080, now: now)
        var events = [Bool]()
        for delta in [59, 60, 61, 1800, 1801, 64800, 64801] {
            reminders.poll(now.addingTimeInterval(Double(delta)), state: state) { _, happy in events.append(happy)
            }
        }
        precondition(events == [true, false, true, false])

        let view = try PetStageView(resources: resources)
        let parent = NSView(frame: view.bounds)
        parent.addSubview(view)
        func hit(_ x: CGFloat, _ y: CGFloat) -> Bool {
            view.hitTest(view.convert(CGPoint(x: x, y: y), to: parent)) === view
        }
        for (i, tier) in tiers.enumerated() {
            var layout = Scene(tier: tier)
            let height = CGFloat([97, 132, 176, 236][i])
            precondition(abs(layout.transform.d * 490 - height) < 0.01)
            layout.capsule = 1
            layout.bubble = Reminders.drink
            view.frame.size = tier.size
            view.scene = layout
            let bar = layout.bar
            precondition(bar.width <= tier.size.width - 12 && bar.height == 44 && view.bounds.contains(bar))
            precondition(CGPoint(x: 288, y: 605).applying(layout.transform).y < bar.minY)
            for j in 0..<5 {
                precondition(hit(bar.minX + (CGFloat(j) + 0.5) * bar.width / 5, bar.midY))
            }
            layout.work = true
            view.frame.size = layout.windowSize
            view.scene = layout
            precondition(hit(layout.keys.midX, layout.keys.midY) && !hit(2, layout.keys.midY))
            precondition(view.bounds.contains(layout.keys) && !layout.bar.intersects(layout.keys))
            for pose in [Pose.idle, .happy, .eat, .curious] {
                layout.pose = pose
                for squash in [-0.09, 0.09] {
                    layout.squash = squash
                    layout.lift = 12
                    precondition(CGPoint(x: 300, y: 520).applying(layout.photoTransform).y > layout.deskTop)
                    layout.lift = 0
                    precondition(CGPoint(x: 330, y: 421).applying(layout.transform).y < layout.deskTop)
                }
            }
            view.frame.size = tier.size
            for mirrored in [true, false] {
                var s = Scene(tier: tier)
                s.mirrored = mirrored
                s.squash = 0.07
                s.lift = 8
                view.scene = s
                let nose = CGPoint(x: 364, y: 299).applying(s.transform)
                precondition(hit(nose.x, nose.y))
                precondition(!hit(1, 1))
                for i in 0..<16 {
                    s.pose = .walk
                    s.walkPhase = Double(i) / 16
                    s.lift = s.gait.bob
                    view.scene = s
                    let shoulder = CGPoint(x: 360, y: 430).applying(s.photoTransform)
                    precondition(hit(shoulder.x, shoulder.y) && !hit(1, 1))
                    for (part, pixel) in [(WalkPart.fn, CGPoint(x: 312, y: 589)),
                                          (.bn, CGPoint(x: 130, y: 580)),
                                          (.ff, CGPoint(x: 380, y: 580)),
                                          (.bf, CGPoint(x: 208, y: 570)),
                                          (.tail, CGPoint(x: 62, y: 473))] {
                        let p = pixel.applying(s.gait.transform(part)).applying(s.transform)
                        precondition(hit(p.x, p.y))
                    }
                    let gap = CGPoint(x: 242, y: 602).applying(s.transform)
                    precondition(!hit(gap.x, gap.y))
                    if i == 0 {
                        // Below the far paw's ground line, within the original near paw.
                        let oldToe = CGPoint(x: 302, y: 600).applying(s.transform)
                        precondition(!hit(oldToe.x, oldToe.y), "Original still must not intercept clicks")
                    }
                }
            }
        }
        view.frame.size = SizeTier.regular.size
        view.scene = Scene(tier: .regular)
        // A foot and the transparent spot above it distinguish flipped alpha lookups.
        let foot = CGPoint(x: 288, y: 580).applying(view.scene.transform)
        let sky = CGPoint(x: 288, y: 60).applying(view.scene.transform)
        precondition(hit(foot.x, foot.y) && !hit(sky.x, sky.y))
        var curious = Scene(tier: .regular)
        curious.pose = .curious
        curious.wear = [.shades]
        view.scene = curious
        // Both photographed eyes must fall inside the prescribed lenses.
        let lens = CGAffineTransform(translationX: 357, y: 246).rotated(by: 12 * .pi / 180)
            .translatedBy(x: -338, y: -232)
        for eye in [CGPoint(x: 305, y: 244), CGPoint(x: 380, y: 215)] {
            let p = eye.applying(curious.photoAlignment).applying(lens.inverted())
            precondition((219...248).contains(p.y) && ((265...320).contains(p.x) || (355...410).contains(p.x)))
        }
        view.scene.work = true
        precondition(hit(153, 297) && !hit(10, 297))
        try renderQA(view, into: URL(fileURLWithPath: CommandLine.arguments[1]))
        print("Behavior checks passed")
    }

    static func checkWalking(_ initial: PetState) throws {
        let area = CGRect(x: -900, y: 50, width: 900, height: 700)
        let panel = CGRect(origin: CGPoint(x: -620, y: 300), size: initial.windowSize)
        var state = initial
        var m = Motion()
        m.lastTouch = 10
        m.nextWalk = 500
        m.nap = true
        m.toggleWalk(10, state: &state)
        precondition(state.allowDesktopWalk && !m.nap && m.walk != nil)
        m.toggleWalk(10, state: &state)
        precondition(!state.allowDesktopWalk && m.walk == nil)
        state.working = true
        m.toggleWalk(10, state: &state)
        precondition(!state.working && (180...380).contains(m.walk!.remaining))
        // Simulate a fresh menu interaction on top of a pending rest.
        m.lastTouch = 10
        m.walk!.direction = -1
        let view = try PetStageView(resources: resources)
        var previousFrame: Data?
        for i in 0...60 {
            let t = 10 + Double(i) / 60
            let p = m.advanceWalk(t, state: state, busy: false, frame: panel, area: area, dt: i == 0 ? 0 : 1 / 60)!
            if i == 1 { precondition(p.x < panel.minX && p.y < panel.minY && p.y > 52) }
            if i >= 20 { precondition(p.y == 52) }
            let scene = m.frame(t, state, dark: false)
            precondition(scene.pose == .walk && scene.mirrored && scene.transform.a < 0)
            precondition(scene.lift <= 2 && scene.wear.isEmpty)
            view.scene = scene
            let clean = try view.snapshot()
            precondition(previousFrame != clean, "Repeated render on consecutive 60 Hz ticks")
            previousFrame = clean
            if i % 10 == 0 {
                view.scene.wear = Set(Accessory.allCases)
                let dressed = try view.snapshot()
                precondition(clean == dressed)
            }
        }
        for tier in SizeTier.allCases { checkGait(tier) }
        let cursor = CGPoint(x: 100, y: 120)
        view.clearHoverForWalk(at: 10, cursor: cursor)
        precondition(view.suppressWalkHover(at: 10.49, cursor: .zero))
        for dx in [1.0, 5, 14] {
            precondition(view.suppressWalkHover(at: 11, cursor: CGPoint(x: 100 + dx, y: 120)))
        }
        precondition(!view.suppressWalkHover(at: 11, cursor: CGPoint(x: 111, y: 130)))
        precondition(!view.suppressWalkHover(at: 11, cursor: cursor))
        view.clearHoverForWalk(at: 12, cursor: cursor)
        view.scene.pose = .idle
        precondition(!view.suppressWalkHover(at: 12.1, cursor: cursor))
        state.custom = true
        try view.setPhoto(resources.appendingPathComponent("happy.png"))
        view.scene = m.frame(11, state, dark: false)
        precondition(view.scene.custom && view.scene.mirrored)
        let photo = try view.snapshot()
        view.scene.walkPhase += 0.25
        let samePhoto = try view.snapshot()
        precondition(photo == samePhoto)
        state.custom = false
        m.walk!.remaining = 1
        _ = m.advanceWalk(11, state: state, busy: false, frame: panel, area: area, dt: 0.1)
        let rest = m.frame(11, state, dark: false)
        precondition(rest.pose == .idle && !rest.mirrored && rest.wear == state.accessories)
        precondition(m.walk == nil && (6...14).contains(m.nextWalk - 11))
        let resume = m.nextWalk
        _ = m.advanceWalk(resume - 0.01, state: state, busy: false, frame: panel, area: area, dt: 0.01)
        precondition(m.walk == nil)
        _ = m.advanceWalk(resume, state: state, busy: false, frame: panel, area: area, dt: 0.01)
        precondition(m.walk != nil)
        _ = m.advanceWalk(resume + 0.1, state: state, busy: true, frame: panel, area: area, dt: 0.01)
        precondition(m.walk == nil)
    }

    static func checkGait(_ tier: SizeTier) {
        var state = PetState()
        state.size = tier
        var motion = Motion()
        motion.walk = Walk(direction: 1, remaining: 300)
        let cycle = Gait.stride * tier.bodyHeight / 490
        var previous = [WalkPart: CGPoint]()
        var maxLift = 0.0
        for i in 0...120 {
            let phase = Double(i) / 120
            motion.walk!.travelled = phase * cycle
            let s = motion.frame(phase * cycle / Walk.speed, state, dark: false)
            precondition(abs(s.walkPhase - phase) < 1e-8 || (i == 120 && s.walkPhase < 1e-8))
            precondition(abs(s.transform.d * 490 - tier.bodyHeight) < 1e-8)
            maxLift = max(maxLift, s.lift)
            for (part, sole) in [(WalkPart.fn, CGPoint(x: 311, y: 604)), (.bf, CGPoint(x: 205, y: 582)),
                                 (.bn, CGPoint(x: 132, y: 597)), (.ff, CGPoint(x: 381, y: 594))] {
                let local = sole.applying(s.gait.transform(part))
                let point = local.applying(s.transform)
                let contact = part == .fn || part == .bf ? i <= 60 || i == 120 : i >= 60 || i == 0
                let floor = s.ground - (part == .bf || part == .ff ? 12 : 1) * s.transform.d
                if contact {
                    precondition(abs(point.y - floor) < 1e-7)
                    if let prev = previous[part], i != 60 && i != 120 {
                        precondition(abs(point.x - prev.x + cycle / 120) < 1e-7, "Planted paw slides")
                    }
                } else if i == 30 || i == 90 {
                    precondition(floor - point.y >= 24 * s.transform.d)
                }
                if let prev = previous[part] {
                    precondition(hypot(point.x - prev.x, point.y - prev.y) < 4 * s.transform.d)
                }
                previous[part] = point
            }
        }
        precondition((1.5...2).contains(maxLift))
    }

    private final class Voice: SoundEngine.Voice {
        var plays = 0, stops = 0
        func play() -> Bool {
            precondition(!Thread.isMainThread)
            plays += 1
            return true
        }
        func stop() {
            precondition(!Thread.isMainThread)
            stops += 1
        }
    }

    static func checkSound() throws {
        func drain(_ sound: SoundEngine) {
            let done = DispatchSemaphore(value: 0)
            sound.queue.async { done.signal() }
            precondition(done.wait(timeout: .now() + 10) == .success, "Audio worker stalled")
        }
        var samples = [Data]()
        var voices = [Voice]()
        let entered = DispatchSemaphore(value: 0), resume = DispatchSemaphore(value: 0)
        let sound = SoundEngine { data in
            precondition(!Thread.isMainThread)
            samples.append(data)
            if samples.count == 1 {
                // Model a HAL stall during player creation, then a sleep before it returns.
                entered.signal()
                precondition(resume.wait(timeout: .now() + 5) == .success)
            }
            if samples.count == 2 { throw CheckFailure("No audio output") }
            let voice = Voice()
            voices.append(voice)
            return voice
        }
        var state = PetState()
        state.muted = true
        sound.play(.chime, state)
        state.muted = false
        state.muteTyping = true
        sound.play(.key, state)
        drain(sound)
        precondition(samples.isEmpty)
        state.muteTyping = false
        sound.play(.chime, state)
        precondition(entered.wait(timeout: .now() + 5) == .success)
        sound.play(.key, state)
        sound.stop()
        resume.signal()
        drain(sound)
        precondition(samples.count == 1 && voices.allSatisfy { $0.plays == 0 })
        sound.play(.chime, state)
        drain(sound)
        precondition(samples.count == 2)
        let start = voices.count
        for cue in SoundEngine.Cue.allCases { sound.play(cue, state) }
        drain(sound)
        let burst = voices.dropFirst(start)
        precondition(burst.count == SoundEngine.Cue.allCases.count)
        precondition(burst.allSatisfy { $0.plays == 1 })
        precondition(burst.filter { $0.stops == 0 }.count == 5)
        sound.stop()
        sound.stop()
        drain(sound)
        precondition(burst.allSatisfy { $0.stops == 1 })
        let first = Array(samples.dropFirst(2))
        let beforeReplay = samples.count
        for cue in SoundEngine.Cue.allCases { sound.play(cue, state) }
        drain(sound)
        precondition(Array(samples.dropFirst(beforeReplay)) == first, "Reuse even noisy samples after sleep")
        precondition(voices.suffix(first.count).allSatisfy { $0.plays == 1 && $0.stops <= 1 })
        sound.stop()
        drain(sound)

        // Decode the actual WAVs and exercise AVAudioPlayer silently on the worker.
        for data in first {
            precondition(data.starts(with: "RIFF".utf8) && data.dropFirst(44).contains { $0 != 0 })
            let player = try AVAudioPlayer(data: data)
            precondition(player.numberOfChannels == 1 && player.duration > 0 && player.duration < 1)
        }
        let native = SoundEngine { data in
            let player = try AVAudioPlayer(data: data)
            player.volume = 0
            return player
        }
        for _ in 0..<3 {
            native.play(.key, state)
            native.play(.chime, state)
            drain(native)
            native.stop()
            drain(native)
        }
    }

    static func checkImmediateActions() throws {
        var state = PetState()
        state.muted = true
        let view = try PetStageView(resources: resources)
        let app = AppDelegate(stage: view, state: state, persist: { _ in })
        NSApp.delegate = app
        defer {
            NSApp.delegate = nil
            NSStatusBar.system.removeStatusItem(app.status)
        }
        app.panel.contentView = view
        view.scene.capsule = 0.72
        // No frame timer is running. Both paths must update before returning.
        app.act(.sleep)
        let direct = view.scene.pose == .sleep && view.scene.night
        app.act(.sleep)
        precondition(view.scene.pose != .sleep)
        let menu = app.fullMenu()
        guard menu.item(withTitle: "坐姿监工…")?.isEnabled == true,
              menu.item(withTitle: "预览提醒（不开相机）")?.isEnabled == true else {
            fputs("FAIL: missing supervision panel and camera-free preview actions\n", stderr)
            exit(1)
        }
        for title in ["四季天气", "窗口散步", "省电模式", "全屏时隐藏桌宠和天气"] {
            let parent = ["省电模式", "全屏时隐藏桌宠和天气"].contains(title)
                ? menu.item(withTitle: "四季天气")?.submenu : menu
            guard parent?.item(withTitle: title)?.isEnabled == true else {
                throw CheckFailure("缺少可用菜单 " + title)
            }
        }
        func choose(_ item: NSMenuItem) {
            precondition(NSApp.sendAction(item.action!, to: item.target, from: item))
            precondition(view.scene.capsule == 0.72)
        }
        choose(menu.item(withTitle: "哄睡")!)
        let asleep = view.scene.pose == .sleep && view.scene.night
        let dress = menu.item(withTitle: "装扮")!.submenu!
        choose(dress.item(withTitle: Accessory.hat.rawValue)!)
        let dressed = view.scene.wear == [.hat]
        precondition(app.motion.nap && app.state.accessories == [.hat])
        guard direct && asleep && dressed else {
            throw CheckFailure("Immediate refresh: action=\(direct), sleep menu=\(asleep), dress=\(dressed)")
        }
        choose(dress.item(withTitle: "全部摘掉")!)
        precondition(view.scene.wear.isEmpty && view.scene.pose == .sleep)
        choose(app.fullMenu().item(withTitle: "叫醒")!)
        precondition(view.scene.pose != .sleep)
        let weather = menu.item(withTitle: "四季天气")!.submenu!
        for choice in Weather.allCases {
            choose(weather.item(withTitle: choice.title)!)
            precondition(view.scene.weather == choice.current)
        }
        choose(weather.item(withTitle: "省电模式")!)
        precondition(app.state.eco)
        choose(weather.item(withTitle: "全屏时隐藏桌宠和天气")!)
        precondition(app.state.avoidFullscreen == true)
        choose(menu.item(withTitle: "快速互动")!.submenu!.item(withTitle: "❄️ 扔雪球")!)
        precondition(app.motion.snowball)
        app.toggleWalk(windows: true)
        precondition(app.state.onWindows && app.state.allowDesktopWalk)
        app.toggleWalk()
        precondition(app.state.allowDesktopWalk && !app.state.onWindows)
        app.toggleWalk()
        precondition(!app.state.allowDesktopWalk)
    }

    static func checkTimerAfterWake() throws {
        let entered = DispatchSemaphore(value: 0), resume = DispatchSemaphore(value: 0)
        let sound = SoundEngine { _ in
            entered.signal()
            precondition(resume.wait(timeout: .now() + 5) == .success)
            return Voice()
        }
        var state = PetState()
        state.battery = false
        let app = try AppDelegate(stage: PetStageView(resources: resources), state: state,
                                  sound: sound, persist: { _ in })
        defer {
            resume.signal()
            resume.signal()
            app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
            NSStatusBar.system.removeStatusItem(app.status)
        }
        // A hidden panel still polls overdue focus reminders and plays the chime.
        func overdueReminder() {
            app.reminders.focusEnd = Date.distantPast
            let limit = Date().addingTimeInterval(2)
            while app.reminders.focusEnd != nil && Date() < limit {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            precondition(app.reminders.focusEnd == nil, "Main queue stopped polling reminders")
        }
        app.motion.ball = app.now
        app.motion.feed = app.now
        app.prepareForSleep()
        precondition(app.motion.ball == -10 && app.motion.feed == -10)
        app.startFrameTimer()
        app.suspendDesktop(for: NSWorkspace.sessionDidResignActiveNotification)
        app.applicationDidChangeScreenParameters(Notification(name: NSApplication.didChangeScreenParametersNotification))
        app.resumeDesktop(after: NSWorkspace.willSleepNotification)
        precondition(app.suspended)
        app.resumeDesktop(after: NSWorkspace.sessionDidResignActiveNotification)
        precondition(!app.suspended)
        app.recoverAfterWake()
        overdueReminder()
        precondition(entered.wait(timeout: .now() + 2) == .success)
        // The first chime is still blocked. A later timer event must run independently.
        overdueReminder()
    }

    static func checkWakeAndPointerRecovery() throws {
        var state = PetState()
        state.size = .regular
        let panel = PetPanel(state)
        let origin = CGPoint(x: 180, y: 220)
        panel.setFrameOrigin(origin)
        let view = try PetStageView(resources: resources)
        view.frame.size = state.windowSize
        view.scene = Scene(tier: .regular)
        panel.contentView = view

        // Hit-testing uses live screen coordinates converted through the window.
        let bodyLocal = CGPoint(x: 364, y: 299).applying(view.scene.transform)
        let bodyInWindow = view.convert(bodyLocal, to: nil)
        let bodyOnScreen = panel.convertPoint(toScreen: bodyInWindow)
        let cornerInWindow = view.convert(CGPoint(x: 4, y: 4), to: nil)
        let cornerOnScreen = panel.convertPoint(toScreen: cornerInWindow)

        _ = view.updatePointer(20.0, screenPoint: bodyOnScreen, pressedButtons: 0, forceSync: false)
        precondition(!panel.ignoresMouseEvents, "Screen point on puppy must enable mouse events")
        precondition(view.hovered, "Hover must be active over puppy")

        _ = view.updatePointer(20.1, screenPoint: cornerOnScreen, pressedButtons: 0, forceSync: false)
        precondition(panel.ignoresMouseEvents, "Screen point in transparent corner must pass through")
        precondition(!view.hovered)

        // Simulate stale WindowServer state after wake: forceSync must re-apply.
        panel.ignoresMouseEvents = true
        _ = view.updatePointer(20.2, screenPoint: bodyOnScreen, pressedButtons: 0, forceSync: true)
        precondition(!panel.ignoresMouseEvents, "forceSync must restore hit-testing on wake")

        // Sleep can swallow left mouse-up while the right button remains pressed.
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: bodyInWindow,
                                      modifierFlags: [], timestamp: 20.21, windowNumber: panel.windowNumber,
                                      context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        view.mouseDown(with: down)
        precondition(view.pressed)
        _ = view.updatePointer(20.22, screenPoint: cornerOnScreen, pressedButtons: 1)
        precondition(view.pressed && !panel.ignoresMouseEvents)
        _ = view.updatePointer(20.23, screenPoint: cornerOnScreen, pressedButtons: 2)
        guard !view.pressed && panel.ignoresMouseEvents else {
            throw CheckFailure("Stale left press survived a right-only button mask")
        }
        view.mouseDown(with: down)
        precondition(view.pressed)
        // resetPointerState clears hover and grace state left across sleep.
        view.clearHoverForWalk(at: 20.3, cursor: bodyOnScreen)
        view.scene.capsule = 1
        view.resetPointerState()
        precondition(!view.hovered && !view.pressed && view.scene.capsule == 0)
        view.scene.pose = .walk
        precondition(!view.suppressWalkHover(at: 20.35, cursor: bodyOnScreen))
    }
}
