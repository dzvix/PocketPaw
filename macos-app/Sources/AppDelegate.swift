import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    lazy var supervisor = Supervisor(pet: self)
    let stage: PetStageView
    let panel: PetPanel
    let hooks = SystemHooks()
    let sound: SoundEngine
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var state: PetState
    let persist: (PetState) -> Void
    var motion = Motion()
    let environment = DesktopEnvironment()
    var physics = PlatformMotion()
    private var pauses = Set<Notification.Name>()
    var suspended: Bool { !pauses.isEmpty }
    var reminders = Reminders()
    var notices = [(String, Bool)]()
    var importing = false
    var menuOpen = false
    var clockItems = [NSMenuItem]()
    private var timer: DispatchSourceTimer?
    private var wakeRetry: DispatchWorkItem?
    private var activity: NSObjectProtocol?
    private var workspaceObservers = [NSObjectProtocol]()
    private var lastFrame = 0.0, lastPoll = 0.0, lastSave = 0.0, lastDecay = 0.0
    private var savedTaps = 0
    private var trusted = false
    private var dark = false
    var now: Double { ProcessInfo.processInfo.systemUptime }

    init(stage: PetStageView, state: PetState = .load(), sound: SoundEngine = SoundEngine(),
         persist: @escaping (PetState) -> Void = { $0.save() }) {
        self.sound = sound
        self.state = state
        self.persist = persist
        self.stage = stage
        self.panel = PetPanel(state)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        state.resetDay(Date())
        if state.custom {
            do { try stage.setPhoto(CustomPetImporter.destination) } catch { state.custom = false }
        }
        stage.frame.size = state.windowSize
        stage.scene = motion.frame(now, state, dark: false)
        stage.autoresizingMask = [.width, .height]
        panel.contentView = stage
        stage.onAction = { [weak self] in self?.act($0) }
        panel.orderFrontRegardless()
        status.button?.image = pawIcon()
        status.button?.imagePosition = .imageLeading
        status.button?.toolTip = "PocketPaw"
        let menu = fullMenu()
        menu.delegate = self
        status.menu = menu
        reminders.scheduleDrink(state.drinkMinutes, now: Date())
        reminders.scheduleHome(state.homeMinutes, now: Date())
        lastDecay = now
        syncMonitor()
        syncActivity()
        let ws = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                self?.prepareForSleep()
            }
        )
        let pairs = [
            (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification),
            (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification),
            (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification),
        ]
        for (pause, resume) in pairs {
            workspaceObservers.append(ws.addObserver(forName: resume, object: nil, queue: .main) { [weak self] _ in
                self?.resumeDesktop(after: pause)
            })
            if pause == NSWorkspace.willSleepNotification { continue }
            workspaceObservers.append(ws.addObserver(forName: pause, object: nil, queue: .main) { [weak self] _ in
                self?.suspendDesktop(for: pause)
                self?.supervisor.stop(.paused)
            })
        }
        workspaceObservers.append(ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                 object: nil, queue: .main) { [weak self] _ in
            self?.recoverAfterWake()
        })
        startFrameTimer()
        supervisor.show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        supervisor.show()
        return true
    }

    func startFrameTimer() {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now(), repeating: 1.0 / (state.eco ? 30 : 60), leeway: .milliseconds(1))
        source.setEventHandler { [weak self] in self?.tick() }
        timer = source
        source.activate()
    }

    func togglePower() {
        state.savePower = !state.eco
        if let timer {
            timer.schedule(deadline: .now(), repeating: 1.0 / (state.eco ? 30 : 60), leeway: .milliseconds(1))
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        environment.hide()
        supervisor.stop()
        let ws = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers { ws.removeObserver(observer) }
        workspaceObservers.removeAll()
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
        persist(state)
        wakeRetry?.cancel()
        timer?.cancel()
        timer = nil
        hooks.monitor(false) {}
        sound.stop()
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        recoverAfterWake()
    }
    func syncActivity() {
        if panel.isVisible {
            if activity == nil {
                activity = ProcessInfo.processInfo.beginActivity(
                    options: [.userInitiatedAllowingIdleSystemSleep],
                    reason: "Desktop pet pointer hit-testing and animation"
                )
            }
        } else if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }

    func suspendDesktop(for reason: Notification.Name) {
        pauses.insert(reason)
        wakeRetry?.cancel()
        environment.hide()
        physics = PlatformMotion()
    }

    func prepareForSleep() {
        suspendDesktop(for: NSWorkspace.willSleepNotification)
        supervisor.stop(.paused)
        wakeRetry?.cancel()
        sound.stop()
        // Invalidate delayed crunch/bounce callbacks still on the main queue.
        motion.feed = -10
        motion.ball = -10
        motion.stopWalk(now)
        persist(state)
    }

    private func syncPanelAfterWake() {
        guard panel.isVisible else { return }
        let t = now
        let origin = panel.frame.origin
        panel.place(origin)
        if panel.frame.origin != origin { motion.stopWalk(t) }
        panel.level = state.alwaysOnTop ? .floating : .normal
        panel.orderFrontRegardless()
        // Hit-test the restored pose and dimensions, never the pre-sleep sprite.
        refreshScene(at: t)
        _ = stage.updatePointer(t, forceSync: true)
    }

    func resumeDesktop(after reason: Notification.Name) {
        pauses.remove(reason)
        recoverAfterWake()
    }

    func recoverAfterWake() {
        guard !suspended else { return }
        environment.hide()
        physics = PlatformMotion()
        wakeRetry?.cancel()
        menuOpen = false
        stage.resetPointerState()
        lastFrame = now
        lastPoll = 0
        syncMonitor()
        syncActivity()
        syncPanelAfterWake()
        // Display geometry can settle late. Don't clear a new click or menu on retry.
        let retry = DispatchWorkItem { [weak self] in
            guard let self, !self.stage.pressed, !self.menuOpen else { return }
            self.syncPanelAfterWake()
        }
        wakeRetry = retry
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: retry)
    }

    func syncMonitor() {
        trusted = hooks.trusted
        hooks.monitor(state.working) { [weak self] in self?.act(.tap) }
    }

    func toggleWalk(windows: Bool = false) {
        let wasWorking = state.working
        physics = PlatformMotion()
        if windows != state.onWindows { state.allowDesktopWalk = false }
        motion.toggleWalk(now, state: &state)
        state.windowWalk = windows && state.allowDesktopWalk
        if wasWorking && !state.working {
            syncMonitor()
            panel.resize(for: state)
        }
        if state.allowDesktopWalk {
            // The command may run before AppKit finishes dismissing the menu.
            menuOpen = false
            stage.clearHoverForWalk(at: now, cursor: NSEvent.mouseLocation)
            if !panel.isVisible {
                panel.orderFrontRegardless()
                syncActivity()
            }
        }
        refreshScene(at: now, capsule: 0)
    }

    private func poll(_ t: Double) {
        supervisor.tick(t)
        let date = Date()
        state.resetDay(date)
        if state.working && hooks.trusted != trusted { syncMonitor() }
        dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        reminders.poll(date, state: state) { [self] text, celebrate in
            if panel.isVisible {
                notices.append((text, celebrate))
            } else if celebrate {
                sound.play(.chime, state)
            }
        }
        refreshClocks(date)
        if t - lastDecay >= 60 {
            lastDecay = t
            state.energy = max(0, min(100, state.energy + (motion.nap ? 5 : -1)))
            state.fullness = max(0, state.fullness - 1)
            state.joy = max(0, state.joy - 1)
            persist(state)
        }
        if t - lastSave >= 5 && savedTaps != state.taps {
            savedTaps = state.taps
            lastSave = t
            persist(state)
        }
    }

    func tick() {
        let t = now
        let dt = min(0.08, max(0, t - lastFrame))
        lastFrame = t
        if t - lastPoll >= 0.5 {
            lastPoll = t
            poll(t)
        }
        guard panel.isVisible && !suspended else {
            notices.removeAll()
            return
        }
        environment.update(t, pet: panel, state: state, walking: motion.walk != nil,
                           perchRise: physics.rise)
        if environment.suppressed {
            if panel.alphaValue != 0 {
                panel.alphaValue = 0
                panel.ignoresMouseEvents = true
                stage.resetPointerState()
            }
            // Keep one copy of each reminder to deliver when full screen ends.
            if notices.count > 1 {
                var seen = Set<String>()
                notices = notices.filter { seen.insert($0.0).inserted }
            }
            return
        }
        if panel.alphaValue == 0 { panel.alphaValue = 1 }
        let opacity = stage.updatePointer(t)
        let busy = stage.pressed || stage.hovered || menuOpen
        if busy { motion.lastTouch = t }
        if t >= motion.bubbleEnd && !notices.isEmpty {
            let (text, celebrate) = notices.removeFirst()
            motion.stopWalk(t)
            motion.lastTouch = t
            motion.nap = false
            motion.say(text, t, duration: 4)
            motion.jump = t
            if celebrate {
                motion.happyEnd = t + 3
                motion.hearts = t
            } else {
                motion.curiousEnd = t + 2
            }
            sound.play(.chime, state)
        }
        if t - motion.lastTouch >= 90 && !state.working && !state.allowDesktopWalk { motion.nap = true }
        var area = panel.screen?.visibleFrame ?? .zero
        if state.onWindows && !state.working && !stage.pressed && !menuOpen {
            let before = panel.frame
            let wasFlying = physics.airborne
            let point = physics.step(frame: before, area: area, ledges: environment.platforms,
                                     dt: dt, canJump: !motion.nap && !busy && opacity == 0
                                         && t >= max(motion.ball + 2.2, motion.feed + 1.14, motion.bubbleEnd),
                                     bodyHeight: state.size.bodyHeight)
            if point != before.origin {
                panel.setFrameOrigin(point)
                if let x = motion.walk?.positionX { motion.walk?.positionX = x + point.x - before.minX }
                motion.walk?.startY = point.y
            }
            if wasFlying && !physics.airborne {
                motion.jump = t - 0.29
                motion.nextWalk = t + 0.35
                state.origin = panel.frame.origin
            }
            area = physics.walkingArea(frame: panel.frame, area: area)
        }
        if let point = motion.advanceWalk(
            t, state: state, busy: busy || opacity > 0 || physics.airborne, frame: panel.frame,
            area: area, dt: dt
        ) {
            panel.setFrameOrigin(point)
        }
        refreshScene(at: t, capsule: opacity)
    }

    func refreshScene(at t: Double, capsule: Double? = nil) {
        var frame = motion.frame(t, state, dark: dark)
        // Recover the fractional distance lost when AppKit aligns the window.
        if let x = motion.walk?.positionX { frame.offset = x - panel.frame.minX }
        frame.capsule = capsule ?? stage.scene.capsule
        if state.onWindows && !state.working {
            frame.perchRise = physics.rise
            if physics.lounging && frame.pose == .idle && !frame.custom && frame.capsule == 0
                && frame.bubble.isEmpty && frame.ball == 0 && !stage.pressed && t - motion.lastTouch > 1 {
                frame.pose = .sleep
            }
        }
        if state.onWindows && !state.working && (physics.airborne || stage.draggingPet) {
            frame.airborne = true
            frame.capsule = 0
            frame.parachute = physics.parachute && !stage.draggingPet
            frame.lean = stage.draggingPet ? min(0.10, max(-0.10, stage.releaseVelocity.x / 7000)) : physics.lean
            if !motion.nap && frame.ball == 0 && frame.food == 0 {
                frame.pose = .walk
                frame.wear = []
                frame.walkPhase = (t * 1.85).truncatingRemainder(dividingBy: 1)
                frame.lift = 3 + frame.gait.bob
            }
        }
        stage.scene = frame
    }

    func gain(_ bond: Int, joy: Int) {
        let old = state.level
        state.joy = min(100, state.joy + joy)
        state.bond += bond
        if state.level > old { notices.append(("升级啦！Lv.\(state.level)", true)) }
    }

    func act(_ action: Action) {
        let t = now
        motion.stopWalk(t)
        motion.lastTouch = t
        if action != .sleep && action != .menu { motion.nap = false }
        switch action {
        case .tap:
            guard state.working else { return }
            state.resetDay(Date())
            state.taps += 1
            if state.taps % 2 == 1 { motion.left = t } else { motion.right = t }
            sound.play(.key, state)
            refreshScene(at: t)
            return
        case .feed:
            motion.feed = t
            state.fullness = min(100, state.fullness + 16)
            gain(3, joy: 6)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.74) { [weak self] in
                guard let self, self.motion.feed == t else { return }
                self.sound.play(.crunch, self.state)
            }
        case .ball, .snowball:
            motion.snowball = action == .snowball
            motion.ball = t
            gain(3, joy: 8)
            for delay in [0.0, 0.495, 0.99, 1.65] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.motion.ball == t else { return }
                    self.sound.play(.bounce, self.state)
                    if delay == 1.65 { self.motion.happyEnd = self.now + 1 }
                }
            }
        case .chicken:
            motion.chicken = t
            sound.play(.squeak, state)
        case .work:
            physics = PlatformMotion()
            state.working.toggle()
            panel.resize(for: state)
            syncMonitor()
            sound.play(.pop, state)
        case .sleep:
            if state.working {
                state.working = false
                panel.resize(for: state)
                syncMonitor()
            }
            motion.nap.toggle()
            motion.bubbleEnd = t
            motion.feed = -10
            motion.ball = -10
            sound.play(.lamp, state)
        case .dress: popMenu(dressMenu())
        case .menu: popMenu(fullMenu())
        case .click:
            if motion.click(t) { gain(10, joy: 10) }
            sound.play(.pop, state)
        case .rub:
            motion.rub = t
            motion.happyEnd = t + 1.6
            motion.hearts = t
            gain(1, joy: 2)
            sound.play(.hum, state)
        case .moved:
            panel.place(panel.frame.origin)
            state.origin = panel.frame.origin
            if state.onWindows && !state.working {
                physics.release(velocity: stage.releaseVelocity)
            } else {
                motion.jump = t - 0.24
            }
        }
        refreshScene(at: now)
        persist(state)
    }

    func popMenu(_ menu: NSMenu) {
        menuOpen = true
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        menuOpen = false
        clockItems.removeAll()
    }

    func photo() {
        importing = true
        importing = CustomPetImporter.choose { [weak self] result in
            guard let self else { return }
            self.importing = false
            do {
                try self.stage.setPhoto(result.get())
                self.state.custom = true
                self.supervisor.refreshPhoto()
                self.persist(self.state)
                self.motion.nap = false
                self.motion.lastTouch = self.now
            } catch {
                let alert = NSAlert(error: error)
                alert.runModal()
            }
        }
    }
}
