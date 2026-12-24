import AppKit
import AVFoundation
import SwiftUI

final class Supervisor: ObservableObject {
    enum Mode: Equatable { case off, preview, authorizing, running, stopping, paused, denied, failed(String) }

    @Published private(set) var mode: Mode = .off
    @Published private(set) var posture = Posture()
    @Published private(set) var stats: ShiftStats
    @Published var delay: Int { didSet { defaults.set(delay, forKey: "delay") } }
    @Published var sensitivity: Int { didSet { defaults.set(sensitivity, forKey: "sensitivity") } }
    @Published var fog: Bool { didSet {
        defaults.set(fog, forKey: "fog")
        overlay.setFog(fog)
    } }
    @Published var audio: Int { didSet {
        defaults.set(audio, forKey: "audio")
        silence()
    } }
    @Published var muted = false { didSet { if muted { silence() } } }
    @Published var customPhoto: NSImage?
    private weak var pet: AppDelegate?
    private let defaults: UserDefaults
    private let camera: CameraInput
    private let overlay = ReminderOverlay()
    private var voice: AVSpeechSynthesizer?
    private var window: NSWindow?
    private var epoch = 0
    private var lastFrame = 0.0, lastSave = 0.0, demoStart = 0.0, lastSound = -100.0
    private var alertTime: Double?
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    var active: Bool { mode == .running || mode == .authorizing }
    var stopping: Bool { mode == .stopping }
    var previewing: Bool { mode == .preview }
    var name: String { customPhoto == nil ? "糯米" : "毛孩子" }
    var displaying: Bool { overlay.visible }

    init(pet: AppDelegate? = nil, defaults: UserDefaults = .standard, camera: CameraInput = Camera()) {
        self.camera = camera
        self.pet = pet
        self.defaults = defaults
        defaults.register(defaults: ["delay": 3, "sensitivity": 1, "fog": true, "audio": 1])
        delay = defaults.integer(forKey: "delay")
        sensitivity = defaults.integer(forKey: "sensitivity")
        fog = defaults.bool(forKey: "fog")
        audio = defaults.integer(forKey: "audio")
        stats = defaults.data(forKey: "stats").flatMap { try? JSONDecoder().decode(ShiftStats.self, from: $0) } ?? ShiftStats()
        stats.resetIfNeeded(Date())
        muted = pet?.state.muted ?? false
        refreshPhoto()
    }

    func refreshPhoto() {
        customPhoto = pet?.state.custom == true ? NSImage(contentsOf: CustomPetImporter.destination) : nil
    }

    func show() {
        if window == nil {
            let view = NSHostingView(rootView: Dashboard(model: self))
            let panel = NSWindow(contentRect: NSRect(origin: .zero, size: Dashboard.size),
                                 styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
            panel.title = "PocketPaw 2.0 · 坐姿监工"
            panel.titlebarAppearsTransparent = true
            panel.titleVisibility = .hidden
            panel.isMovableByWindowBackground = true
            panel.isReleasedWhenClosed = false
            panel.appearance = NSAppearance(named: .aqua)
            panel.contentView = view
            panel.center()
            window = panel
        }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func start() {
        guard !active && !stopping else { return }
        stop()
        mode = .authorizing
        let ticket = epoch
        let resolve: (Bool) -> Void = { [weak self] allowed in
            guard let self, ticket == self.epoch else { return }
            guard allowed else { self.stop(.denied); return }
            self.mode = .running
            self.lastFrame = self.now
            self.camera.start { [weak self] event in
                guard let self, ticket == self.epoch else { return }
                switch event {
                case let .failed(message): self.stop(.failed(message))
                case let .sample(sample, time):
                    guard self.now - time < 0.85 else { return }
                    self.receive(sample, at: time)
                }
            }
        }
        camera.authorize(resolve)
    }

    func calibrate() {
        guard mode == .running else { return }
        clearReminder()
        posture = Posture()
    }

    func stop(_ next: Mode = .off) {
        guard !stopping else { return }
        epoch += 1
        if mode == .running {
            mode = .stopping
            camera.stop { [weak self] in self?.mode = next }
            save()
        } else {
            mode = next
        }
        posture = Posture()
        clearReminder()
    }

    func preview() {
        guard !active && !stopping && !previewing else { return }
        mode = .preview
        demoStart = now
        warn(.near, at: demoStart)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(stats) { defaults.set(data, forKey: "stats") }
        lastSave = now
    }

    func tick(_ t: Double) {
        if !Calendar.current.isDateInToday(stats.day) { stats = ShiftStats(); save() }
        if previewing && t - demoStart >= 4 { stop(); praise(); return }
        if mode == .running {
            if t - lastFrame > 6 { stop(.failed("相机没有响应，请检查连接后重试。")); return }
            if t - lastFrame > 0.85 && posture.available {
                posture.accept(nil, at: t, delay: Double(delay), sensitivity: 1)
                clearReminder()
            }
            if t - lastSave > 10 { save() }
        }
        // Never leave the desktop covered if someone keeps reading/writing.
        if let began = alertTime, t - began >= 7 { overlay.hide() }
    }

    private func receive(_ sample: Reading?, at time: Double) {
        let elapsed = time - lastFrame
        lastFrame = time
        let previous = posture
        let scale = sensitivity == 0 ? 1.3 : sensitivity == 2 ? 0.73 : 1
        posture.accept(sample, at: time, delay: Double(delay), sensitivity: scale)
        if !previous.ready && posture.ready {
            react("记住啦，我来盯梢！", happy: true)
        }
        if previous.ready && previous.available && posture.available && (0...0.85).contains(elapsed) {
            stats.track(elapsed, bad: posture.alert)
        }
        if let issue = posture.issue, posture.alert {
            if previous.issue != issue && overlay.visible {
                overlay.update(issue: issue)
            }
            if alertTime == nil {
                stats.warnings += 1
                warn(issue, at: time)
                save()
            }
        } else if alertTime != nil {
            clearReminder()
            if posture.available && posture.issue == nil { praise() }
        } else if previous.issue == nil && posture.issue != nil {
            react("嗯？", happy: false)
        }
    }

    private func react(_ text: String, happy: Bool) {
        guard let pet else { return }
        let t = pet.now
        pet.motion.stopWalk(t)
        pet.motion.nap = false
        pet.motion.lastTouch = t
        pet.motion.say(text, t)
        pet.motion.jump = t
        if happy {
            pet.motion.happyEnd = t + 1.8
            pet.motion.hearts = t
        } else {
            pet.motion.happyEnd = 0
            pet.motion.curiousEnd = t + 2
        }
    }

    private func silence() {
        if let voice, voice.isSpeaking { voice.stopSpeaking(at: .immediate) }
    }
    private func clearReminder() {
        alertTime = nil
        overlay.hide()
        silence()
    }
    private func praise() { react("这就对啦！", happy: true) }
    private func warn(_ issue: Issue, at time: Double) {
        alertTime = time
        react(issue.rawValue, happy: false)
        overlay.show(issue: issue, demo: previewing, photo: customPhoto, fog: fog) { [weak self] in
            guard let self else { return }
            self.stop(self.previewing ? .off : .paused)
        }
        guard !muted, audio > 0, previewing || time - lastSound > 15 else { return }
        if !previewing { lastSound = time }
        if audio == 2, let chinese = AVSpeechSynthesisVoice(language: "zh-CN") {
            if voice == nil { voice = AVSpeechSynthesizer() }
            let sentence = AVSpeechUtterance(string: issue.message)
            sentence.voice = chinese
            sentence.volume = 0.6
            voice?.speak(sentence)
        } else if let pet { pet.sound.play(.chime, pet.state) }
    }
}
